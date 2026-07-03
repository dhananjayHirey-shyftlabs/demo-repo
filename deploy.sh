#!/usr/bin/env bash
# One-shot EC2 deploy for Synapse (frontend + backend + redis via docker compose).
# Run in AWS CloudShell (ap-south-1) AFTER uploading source.zip to CloudShell:
#   bash deploy.sh
set -euo pipefail

REGION="ap-south-1"
APP="synapse"
ZIP="source.zip"
INSTANCE_TYPE="t3.medium"

[ -f "$ZIP" ] || { echo "ERROR: $ZIP not found. Upload it via CloudShell Actions > Upload file."; exit 1; }

ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
BUCKET="${APP}-deploy-${ACCOUNT_ID}-${REGION}"

echo "==> 1/5 S3 bucket + upload source"
aws s3 mb "s3://${BUCKET}" --region "$REGION" 2>/dev/null || true
aws s3 cp "$ZIP" "s3://${BUCKET}/${ZIP}"

echo "==> 2/5 IAM instance role"
if ! aws iam get-role --role-name "${APP}-ec2-role" >/dev/null 2>&1; then
  aws iam create-role --role-name "${APP}-ec2-role" --assume-role-policy-document '{
    "Version":"2012-10-17",
    "Statement":[{"Effect":"Allow","Principal":{"Service":"ec2.amazonaws.com"},"Action":"sts:AssumeRole"}]}' >/dev/null
  aws iam attach-role-policy --role-name "${APP}-ec2-role" \
    --policy-arn arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore
  aws iam put-role-policy --role-name "${APP}-ec2-role" --policy-name s3-deploy-read \
    --policy-document "{\"Version\":\"2012-10-17\",\"Statement\":[{\"Effect\":\"Allow\",\"Action\":[\"s3:GetObject\"],\"Resource\":\"arn:aws:s3:::${BUCKET}/*\"}]}"
  aws iam create-instance-profile --instance-profile-name "${APP}-ec2-profile" >/dev/null
  aws iam add-role-to-instance-profile --instance-profile-name "${APP}-ec2-profile" \
    --role-name "${APP}-ec2-role"
  echo "    waiting for instance profile to propagate..."; sleep 12
fi

echo "==> 3/5 Security group"
VPC_ID=$(aws ec2 describe-vpcs --filters Name=isDefault,Values=true --query 'Vpcs[0].VpcId' --output text --region "$REGION")
SG_ID=$(aws ec2 describe-security-groups --filters Name=group-name,Values="${APP}-sg" Name=vpc-id,Values="$VPC_ID" \
  --query 'SecurityGroups[0].GroupId' --output text --region "$REGION" 2>/dev/null || echo None)
if [ "$SG_ID" = "None" ] || [ -z "$SG_ID" ]; then
  SG_ID=$(aws ec2 create-security-group --group-name "${APP}-sg" --description "Synapse app" \
    --vpc-id "$VPC_ID" --query GroupId --output text --region "$REGION")
  for p in 22 3000 8009; do
    aws ec2 authorize-security-group-ingress --group-id "$SG_ID" --protocol tcp --port "$p" \
      --cidr 0.0.0.0/0 --region "$REGION" >/dev/null
  done
fi
echo "    SG: $SG_ID"

echo "==> 4/5 Launch instance"
AMI_ID=$(aws ssm get-parameter \
  --name /aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id \
  --query Parameter.Value --output text --region "$REGION")

cat > /tmp/user-data.sh <<USERDATA
#!/bin/bash
set -x
exec > /var/log/synapse-deploy.log 2>&1
apt-get update
apt-get install -y ca-certificates curl unzip
# Docker
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu noble stable" > /etc/apt/sources.list.d/docker.list
apt-get update && apt-get install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin
# AWS CLI (for S3 pull via instance role)
curl -s "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o /tmp/awscliv2.zip
unzip -q /tmp/awscliv2.zip -d /tmp && /tmp/aws/install
# Fetch source
mkdir -p /opt/app && cd /opt/app
aws s3 cp "s3://${BUCKET}/${ZIP}" source.zip --region ${REGION}
unzip -q source.zip
# Public IP via IMDSv2
TOKEN=\$(curl -s -X PUT http://169.254.169.254/latest/api/token -H "X-aws-ec2-metadata-token-ttl-seconds: 300")
PUBIP=\$(curl -s -H "X-aws-ec2-metadata-token: \$TOKEN" http://169.254.169.254/latest/meta-data/public-ipv4)
export NEXT_PUBLIC_API_URL="http://\${PUBIP}:8009"
export CORS_ORIGINS="http://\${PUBIP}:3000"
docker compose up -d --build
echo "DEPLOY_DONE http://\${PUBIP}:3000"
USERDATA

INSTANCE_ID=$(aws ec2 run-instances \
  --image-id "$AMI_ID" --instance-type "$INSTANCE_TYPE" \
  --security-group-ids "$SG_ID" \
  --iam-instance-profile Name="${APP}-ec2-profile" \
  --block-device-mappings '[{"DeviceName":"/dev/sda1","Ebs":{"VolumeSize":30,"VolumeType":"gp3"}}]' \
  --user-data file:///tmp/user-data.sh \
  --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=${APP}}]" \
  --query 'Instances[0].InstanceId' --output text --region "$REGION")

echo "==> 5/5 Waiting for instance..."
aws ec2 wait instance-running --instance-ids "$INSTANCE_ID" --region "$REGION"
PUBIP=$(aws ec2 describe-instances --instance-ids "$INSTANCE_ID" \
  --query 'Reservations[0].Instances[0].PublicIpAddress' --output text --region "$REGION")

echo ""
echo "======================================================"
echo " Instance: $INSTANCE_ID"
echo " Frontend: http://${PUBIP}:3000"
echo " Backend:  http://${PUBIP}:8009"
echo " First build takes ~5-10 min. Check progress:"
echo "   aws ssm start-session --target $INSTANCE_ID --region $REGION"
echo "   then: tail -f /var/log/synapse-deploy.log"
echo "======================================================"

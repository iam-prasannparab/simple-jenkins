# Step-by-Step Guide (AWS + Windows Laptop)

This guide assumes:

- Terraform runs on your **Windows laptop**.
- Everything else runs **on AWS**.
- Ansible runs on the Jenkins EC2 instance, not on your laptop.
- You have an AWS account, a GitHub account and a Docker Hub account.

The project creates real AWS resources that cost money. Complete the cleanup section when you are
finished practising.

---

## 0. What you will do

1. Push this project to GitHub.
2. Run Terraform on Windows to create the VPC, EKS cluster and Jenkins EC2 instance.
3. SSH to Jenkins and run Ansible to install Jenkins, Maven, Docker, kubectl, Helm, SonarQube and
   Artifactory.
4. Configure Jenkins, SonarQube and Artifactory in the browser.
5. Run the Jenkins pipeline to build and deploy the application to EKS.
6. Install Prometheus and Grafana with Helm.
7. Verify the application, metrics and dashboards.
8. Destroy everything.

---

## 1. Before you start

### Accounts and tools

- AWS account with administrator permissions (for the demo only)
- Terraform installed on Windows (`terraform version`)
- AWS CLI v2 installed on Windows (`aws --version`)
- Git for Windows (`git --version`)
- OpenSSH client (`ssh -V`)
- GitHub account
- Docker Hub account
- An EC2 key pair in the AWS region you will use

### Create the Docker Hub repository

1. Log in to https://hub.docker.com.
2. Create a **public** repository named `simple-app`.
3. Note your Docker Hub username. It replaces `yourdockerhubuser` in the Jenkinsfile.

### Decide the AWS region

This guide uses `us-east-1`. You can use another region, but change it in both Terraform and the
Jenkinsfile.

---

## 2. Push the project to GitHub

Open PowerShell in the project folder:

```powershell
cd C:\path\to\simple-jenkins

git init
git add .
git commit -m "Initial simple-jenkins CI/CD project"
git branch -M main
git remote add origin https://github.com/<your-github-user>/simple-jenkins.git
git push -u origin main
```

Before pushing, open `jenkins/Jenkinsfile` and update:

```groovy
DOCKERHUB_USER = 'yourdockerhubuser'
AWS_REGION     = 'us-east-1'
EKS_CLUSTER    = 'simple-eks'
```

The `.gitignore` already excludes `terraform.tfvars` and `*.pem`, so do not force-add them.

If you do not want to use GitHub, you can copy the project to the EC2 instance with `scp` later, but
the Jenkins pipeline expects a Git repository. GitHub is the simplest option.

---

## 3. Configure AWS CLI on Windows

If you have not configured credentials:

```powershell
aws configure
```

Enter:

- AWS Access Key ID
- AWS Secret Access Key
- Default region: `us-east-1`
- Default output format: `json`

Verify:

```powershell
aws sts get-caller-identity
```

Do not create access keys for the root account. Use an IAM user with the required permissions for
this demo. For personal learning, an admin IAM user is acceptable, but production should use least
privilege and federation.

---

## 4. Create the EC2 key pair

### Option A: AWS Console (recommended for beginners)

1. Open EC2 in the AWS Console.
2. Go to **Key Pairs** > **Create key pair**.
3. Name: `simple-jenkins-key`.
4. Type: RSA.
5. Format: `.pem`.
6. Download and keep the file safe.

### Option B: AWS CLI

```powershell
aws ec2 create-key-pair --key-name simple-jenkins-key --query KeyMaterial --output text > simple-jenkins-key.pem
```

Using PowerShell redirection can sometimes change the file. If SSH fails, create the key pair in the
console instead.

Fix Windows permissions for the private key:

```powershell
icacls "C:\Users\<you>\Downloads\simple-jenkins-key.pem" /inheritance:r
icacls "C:\Users\<you>\Downloads\simple-jenkins-key.pem" /grant:r "$($env:USERNAME):(R)"
```

---

## 5. Find your public IP

Terraform limits SSH, Jenkins, SonarQube and Artifactory access to your IP.

```powershell
(Invoke-RestMethod https://checkip.amazonaws.com).Trim()
```

Add `/32` to the result. For example, if the IP is `203.0.113.10`, use `203.0.113.10/32`.

If your ISP changes your IP, update `my_ip` in `terraform.tfvars` and run `terraform apply` again.

---

## 6. Configure Terraform

```powershell
cd C:\path\to\simple-jenkins\terraform
Copy-Item terraform.tfvars.example terraform.tfvars
notepad terraform.tfvars
```

Set at least:

```hcl
aws_region  = "us-east-1"
key_name    = "simple-jenkins-key"
my_ip       = "203.0.113.10/32"
```

Optional:

```hcl
jenkins_instance_type = "t3.large"
node_instance_type    = "t3.large"
cluster_version       = "1.35"
```

If EKS does not support the selected Kubernetes version in your region, change `cluster_version` to
a version shown as available in the EKS console.

---

## 7. Create the infrastructure

```powershell
terraform init
terraform fmt
terraform validate
terraform plan -out=tfplan
terraform apply tfplan
```

This takes roughly 15-25 minutes because EKS, the node group and the NAT Gateway take time.

When it finishes, note the outputs:

```powershell
terraform output
terraform output -raw jenkins_public_ip
```

You should see:

- Jenkins URL
- SonarQube URL
- Artifactory URL
- SSH command
- EKS cluster name
- `aws eks update-kubeconfig` command

### What Terraform created

- VPC with two public and two private subnets
- One NAT Gateway
- EKS cluster with one managed node group
- IAM role and instance profile for Jenkins
- EKS access entry giving the Jenkins role cluster admin access
- Security group allowing your IP to reach SSH, 8080, 9000 and 8081-8082
- Amazon Linux 2023 EC2 instance with Ansible installed

---

## 8. Connect to the Jenkins EC2 instance

```powershell
ssh -i C:\Users\<you>\Downloads\simple-jenkins-key.pem ec2-user@<JENKINS_PUBLIC_IP>
```

If SSH refuses the key, check:

- You are using `ec2-user`, not `ubuntu` or `root`.
- You are using the matching `.pem` file.
- The Windows ACL permissions are correct.
- The security group allows your current public IP.

On the server, verify Ansible:

```bash
ansible --version
```

If Ansible is missing (cloud-init may still be running), wait a minute and run:

```bash
sudo dnf install -y python3 python3-pip git
sudo python3 -m venv /opt/ansible
sudo /opt/ansible/bin/pip install --upgrade pip
sudo /opt/ansible/bin/pip install ansible
sudo ln -sf /opt/ansible/bin/ansible /usr/local/bin/ansible
sudo ln -sf /opt/ansible/bin/ansible-playbook /usr/local/bin/ansible-playbook
sudo ln -sf /opt/ansible/bin/ansible-galaxy /usr/local/bin/ansible-galaxy
```

---

## 9. Clone the repository and run Ansible

```bash
git clone https://github.com/<your-github-user>/simple-jenkins.git
cd simple-jenkins/ansible
ansible-playbook -i inventory.ini playbook.yml
```

The playbook takes about 5-10 minutes. It installs:

- Java 17 (Amazon Corretto)
- Git, tar, unzip and Docker
- Maven 3.9.9
- Jenkins
- Docker Compose plugin
- kubectl
- Helm
- AWS CLI v2
- SonarQube, PostgreSQL and Artifactory containers

Check the result:

```bash
sudo systemctl status jenkins
sudo docker ps
```

SonarQube and Artifactory can take 2-5 minutes to become ready.

```bash
curl -I http://localhost:8080
curl -I http://localhost:9000
curl -I http://localhost:8082
```

`curl -I` may return a redirect or an error code while the applications are still starting. Open
them in a browser when they are ready.

---

## 10. First Jenkins login

Open:

```text
http://<JENKINS_PUBLIC_IP>:8080
```

Get the initial password:

```bash
sudo cat /var/lib/jenkins/secrets/initialAdminPassword
```

Steps:

1. Enter the initial password.
2. Choose **Install suggested plugins**.
3. Create an admin user.
4. Set the Jenkins URL to `http://<JENKINS_PUBLIC_IP>:8080/`.
5. Finish and log in.

### Install extra plugins

Go to **Manage Jenkins > Plugins > Available plugins** and install:

- SonarQube Scanner
- Docker Pipeline
- Kubernetes CLI
- Git
- Pipeline: Stage View (optional but helpful)
- Blue Ocean (optional)

Restart Jenkins if the plugin installation asks for it.

---

## 11. Configure SonarQube

Open:

```text
http://<JENKINS_PUBLIC_IP>:9000
```

1. Log in with `admin` / `admin`.
2. Change the password when prompted.
3. Create the project:
   - Go to **Projects** > **Create Project** > **Manually**.
   - Project display name: `simple-app`
   - Project key: `simple-app`
   - Set a baseline if prompted.
4. Generate a token:
   - Click your avatar > **My Account** > **Security**.
   - Token name: `jenkins`
   - Generate and copy the token.

### Create a simple quality gate for the demo

The default **Sonar way** gate requires 80% coverage on new code. This small demo does not collect
coverage, so it can fail the gate. For the demo:

1. Go to **Administration > Quality Gates**.
2. Create a gate named `simple-jenkins-gate`.
3. Add a condition such as **Blocker issues** > 0 = fail (or **Critical issues** > 0 = fail).
4. Assign this gate to the `simple-app` project.

This still demonstrates the quality gate concept without requiring a full coverage setup. In a real
project, add JaCoCo and keep the stricter gate.

### Add the SonarQube webhook

1. Go to **Administration > Configuration > Webhooks**.
2. Create a webhook:
   - Name: `jenkins`
   - URL: `http://localhost:8080/sonarqube-webhook/`
3. Save.

Because Jenkins and SonarQube are on the same EC2 instance, `localhost` is correct.

---

## 12. Configure Artifactory

Open:

```text
http://<JENKINS_PUBLIC_IP>:8082
```

1. Log in with the default credentials. For the OSS container this is usually `admin` / `password`.
   If that does not work, check the container logs or the first-run wizard for the generated admin
   password: `sudo docker logs artifactory 2>&1 | grep -i -A2 password`.
2. Change the admin password when prompted.
3. Confirm that a local repository named `example-repo-local` exists.
4. If it does not exist, create one:
   - Go to **Administration > Repositories > Create a Repository**.
   - Choose **Local**.
   - Package type: **Generic**.
   - Repository key: `example-repo-local`.
   - Save.

The Jenkinsfile uploads the WAR to `example-repo-local`. Port **8081** is the Artifactory router used
for uploads, and port **8082** is the web UI.

---

## 13. Configure Jenkins credentials and SonarQube server

### Add credentials

Go to **Manage Jenkins > Credentials > System > Global credentials (unrestricted) > Add Credentials**.

Create:

1. Docker Hub
   - Kind: Username with password
   - ID: `dockerhub-creds`
   - Username: your Docker Hub username
   - Password: your Docker Hub password or access token

2. Artifactory
   - Kind: Username with password
   - ID: `artifactory-creds`
   - Username: `admin`
   - Password: the Artifactory admin password you set

3. SonarQube token
   - Kind: Secret text
   - ID: `sonar-token`
   - Secret: the token generated in SonarQube

### Add the SonarQube server

Go to **Manage Jenkins > System > SonarQube servers**.

1. Check **Enable injection of SonarQube server configuration as build environment variables**.
2. Add a server:
   - Name: `sonar`
   - Server URL: `http://localhost:9000`
   - Server authentication token: `sonar-token`
3. Save.

The name `sonar` must match `withSonarQubeEnv('sonar')` in the Jenkinsfile.

### Optional global tools

The pipeline uses `mvn`, `docker`, `kubectl` and `aws` from the system PATH, so global tools are not
required. If you prefer Jenkins tool management:

- JDK: name `jdk17`, `JAVA_HOME=/usr/lib/jvm/java-17-amazon-corretto`
- Maven: name `m3`, `MAVEN_HOME=/opt/apache-maven-3.9.9`

---

## 14. Verify the Jenkins host can reach EKS

On the Jenkins EC2 instance:

```bash
aws sts get-caller-identity
aws eks update-kubeconfig --region us-east-1 --name simple-eks
kubectl get nodes
```

You should see the IAM role name and one EKS node in `Ready` state.

If `kubectl` returns `Unauthorized`, the EKS access entry was not created or the region/cluster name
is wrong. Check the Terraform output and run `terraform apply` again if needed.

---

## 15. Create the Jenkins pipeline job

1. Open Jenkins.
2. Click **New Item**.
3. Name: `simple-app-pipeline`.
4. Select **Pipeline**.
5. Under **Pipeline**:
   - Definition: **Pipeline script from SCM**
   - SCM: **Git**
   - Repository URL: `https://github.com/<your-user>/simple-jenkins.git`
   - Branch specifier: `*/main`
   - Script path: `jenkins/Jenkinsfile`
6. Save.
7. Click **Build Now**.

If the repository is private, add a GitHub credential and select it in the SCM configuration.

### Expected pipeline flow

1. Checkout
2. Build and Unit Test
3. SonarQube Analysis
4. Quality Gate
5. Publish WAR to Artifactory
6. Build Docker Image
7. Push Docker Image
8. Deploy to EKS

The first build takes longer because Maven and Docker download dependencies.

---

## 16. Verify the deployment

On the Jenkins instance:

```bash
kubectl -n simple-app get pods,svc,deploy
kubectl -n simple-app get svc simple-app
```

Wait until both pods are `Running` and `READY 1/1`.

Get the application URL:

```bash
kubectl -n simple-app get svc simple-app -o jsonpath='{.status.loadBalancer.ingress[0].hostname}'
```

It may take 2-5 minutes for AWS to create the load balancer. Then open:

```text
http://<LOAD_BALANCER_HOSTNAME>/
http://<LOAD_BALANCER_HOSTNAME>/api/hello?name=DevOps
http://<LOAD_BALANCER_HOSTNAME>/actuator/health
http://<LOAD_BALANCER_HOSTNAME>/actuator/prometheus
```

You should see the JSON responses and Prometheus metrics.

If the load balancer does not appear, check:

```bash
kubectl -n simple-app describe svc simple-app
kubectl -n simple-app get events --sort-by=.lastTimestamp
```

---

## 17. Install Prometheus and Grafana

On the Jenkins EC2 instance, make sure kubectl is configured for the cluster:

```bash
aws eks update-kubeconfig --region us-east-1 --name simple-eks
```

Then install the chart:

```bash
cd ~/simple-jenkins/helm
chmod +x install-monitoring.sh
./install-monitoring.sh
```

This creates the `monitoring` namespace and installs the `kube-prometheus-stack` Helm chart.

Check:

```bash
kubectl -n monitoring get pods
kubectl -n monitoring get svc
```

Wait until the Prometheus, Grafana, Operator, node-exporter and kube-state-metrics pods are running.

### Open Grafana

```bash
kubectl -n monitoring get svc monitoring-grafana
```

Use the external hostname on port 80.

- Username: `admin`
- Password: `Admin12345` (from `helm/monitoring-values.yaml`)

Change the password after logging in, especially if the load balancer is public.

### Enable application metrics

Apply the ServiceMonitor after the monitoring stack is installed, because the CRD must exist first:

```bash
kubectl apply -f ~/simple-jenkins/kubernetes/servicemonitor.yaml
kubectl -n simple-app get servicemonitor
```

### Check Prometheus targets

Prometheus is a ClusterIP service. Keep this command running in one SSH session:

```bash
kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-prometheus 9090:9090
```

In a second PowerShell window, create an SSH tunnel to the Jenkins host:

```powershell
ssh -i C:\Users\<you>\Downloads\simple-jenkins-key.pem -L 9090:localhost:9090 ec2-user@<JENKINS_PUBLIC_IP>
```

Then open `http://localhost:9090` on Windows and go to **Status > Targets**. The `simple-app` target
should be `UP`.

### Add a dashboard

In Grafana:

1. Go to **Dashboards > Import**.
2. Import a JVM/Micrometer dashboard, for example dashboard ID `11378` or `4701`.
3. Select the Prometheus data source when prompted.
4. Open the dashboard and check the application metrics.

The default kube-prometheus-stack dashboards already show cluster, node and pod metrics.

---

## 18. Optional: GitHub webhook

For a webhook, GitHub must be able to reach Jenkins. The default security group only allows your IP,
so the webhook will time out unless you change it.

Options:

- Use **Build Now** manually for the demo. This is recommended.
- Temporarily allow port 8080 from a wider range. This is not recommended without HTTPS.
- Put Jenkins behind an HTTPS reverse proxy or use a tunnel such as ngrok.

If you make Jenkins reachable:

1. GitHub repository > **Settings > Webhooks > Add webhook**.
2. Payload URL: `http://<JENKINS_PUBLIC_IP>:8080/github-webhook/`.
3. Content type: `application/json`.
4. Event: **Just the push event**.
5. In the Jenkins job, enable **GitHub hook trigger for GITScm polling**.

---

## 19. Troubleshooting

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| `terraform init` cannot download modules | Network/proxy or registry issue | Check internet, proxy, run `terraform init -upgrade` |
| EKS version not supported | Version retired in region | Change `cluster_version` in `terraform.tfvars` |
| SSH permission denied | Wrong key, user or ACL | Use `ec2-user`, correct `.pem`, fix `icacls` |
| Jenkins page not loading | Jenkins still starting or port blocked | `systemctl status jenkins`, check security group |
| SonarQube page not loading | Container still starting or OOM | `docker logs <sonar>`, `free -m`, use larger instance |
| Artifactory page not loading | Container still starting | `docker ps`, `docker logs <artifactory>` |
| Pipeline cannot find `mvn` | PATH issue | Check `/usr/local/bin/mvn`, verify with `sudo -u jenkins which mvn` |
| Docker permission denied | Jenkins not in docker group | `sudo usermod -aG docker jenkins`, restart Jenkins |
| Quality Gate times out | Webhook missing/wrong | Add `http://localhost:8080/sonarqube-webhook/` |
| Artifactory upload 404 | Wrong repo or port | Use `example-repo-local` and port 8081 |
| `kubectl` Unauthorized | EKS access entry missing | Check IAM role and Terraform access entry |
| Pods `ImagePullBackOff` | Wrong tag or private image | Check Docker Hub repo and image tag |
| Service has no external hostname | Load balancer still provisioning | Wait, then `kubectl describe svc` |
| Grafana has no app metrics | ServiceMonitor not discovered | Check labels, namespace, target in Prometheus |
| `terraform destroy` dependency error | ELB/ENI still in VPC | Delete k8s LoadBalancer Service and Helm release first |

---

## 20. Cleanup

Do this after the demo to stop billing.

### Step 1: Delete the Kubernetes resources

```bash
kubectl delete -f ~/simple-jenkins/kubernetes/
```

This removes the application, Service and namespace. Deleting the Service of type LoadBalancer
removes the AWS load balancer.

### Step 2: Uninstall monitoring

```bash
helm uninstall monitoring -n monitoring
```

This removes the Grafana load balancer and the monitoring resources.

### Step 3: Wait

Wait a few minutes for AWS to delete the load balancers and network interfaces.

### Step 4: Destroy the infrastructure

On Windows:

```powershell
cd C:\path\to\simple-jenkins\terraform
terraform destroy
```

Type `yes` when prompted.

### Step 5: Verify in AWS

Check the AWS console for leftover:

- EC2 instances
- EKS clusters
- NAT Gateways
- Load balancers
- EBS volumes
- Elastic IPs

Delete anything left over manually if necessary.

---

## 21. Cost estimate

Approximate hourly cost in `us-east-1` for the demo:

| Resource | Approximate cost |
| --- | --- |
| EKS control plane | about $0.10/hour |
| Jenkins EC2 `t3.large` | about $0.08/hour |
| EKS node `t3.large` | about $0.08/hour |
| NAT Gateway | about $0.045/hour plus data |
| Load balancers | about $0.02-$0.03/hour each |
| EBS volumes | small, a few cents per GB per month |

Expect roughly **$0.30-$0.40 per hour** while everything is running. Destroy the project when you
are not using it.

---

## 22. Final demo checklist

Use this checklist when practising for the interview:

- [ ] Terraform output shows Jenkins, SonarQube and Artifactory URLs
- [ ] Jenkins is reachable and plugins are installed
- [ ] SonarQube token and webhook are configured
- [ ] Artifactory `example-repo-local` repository exists
- [ ] Jenkins credentials `dockerhub-creds`, `artifactory-creds`, `sonar-token` exist
- [ ] SonarQube server name is `sonar`
- [ ] Jenkins can run `aws eks update-kubeconfig` and `kubectl get nodes`
- [ ] Pipeline completes all stages
- [ ] Two application pods are running in `simple-app`
- [ ] Application load balancer URL returns the JSON responses
- [ ] `kubectl -n simple-app get servicemonitor` exists
- [ ] Prometheus target for `simple-app` is UP
- [ ] Grafana shows cluster and application metrics
- [ ] You can explain the pipeline stages and the purpose of each tool
- [ ] You can explain how to roll back and how to clean up

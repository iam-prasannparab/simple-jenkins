# Simple Jenkins CI/CD and Monitoring Project

A small, interview-friendly DevOps project that takes a Spring Boot application from Git to
Kubernetes using Jenkins. The same project also installs Prometheus and Grafana with Helm so the
application and cluster can be monitored.

This is intentionally a **learning/demo** project. It is not fully production hardened, but it
uses the same flow and tools that a real CI/CD platform uses.

---

## 1. Architecture

```text
+-----------+     git push      +-----------------------+
| Developer | ----------------> | GitHub repository     |
+-----------+                   +-----------+-----------+
                                            |
                              webhook or manual build
                                            |
                                            v
                             +-----------------------------+
                             | Jenkins EC2 (Amazon Linux)  |
                             | Maven | Docker | AWS CLI    |
                             | kubectl | Helm | Ansible    |
                             +------+--------+-------------+
                                    |        |
                 +------------------+        +-------------------+
                 |                                               |
                 v                                               v
       +-------------------+                          +---------------------+
       | SonarQube :9000   |                          | Artifactory :8082   |
       | code analysis     |                          | WAR artifact store  |
       | quality gate      |                          +---------------------+
       +---------+---------+
                 |
                 | quality gate OK
                 v
       +-------------------+      docker push      +-------------------+
       | Build WAR + image | --------------------> | Docker Hub        |
       +---------+---------+                       +---------+---------+
                 |                                           |
                 | kubectl apply                             | image pull
                 v                                           v
       +---------------------------------------------------------------+
       | EKS cluster                                                   |
       |                                                               |
       | namespace simple-app                                           |
       |   Deployment (2 pods) + Service type LoadBalancer              |
       |                                                               |
       | namespace monitoring                                          |
       |   kube-prometheus-stack (Prometheus, Grafana, exporters)       |
       +---------------------------------------------------------------+
```

The Jenkins EC2 instance, VPC, EKS cluster, IAM roles and node group are created by Terraform.
Ansible configures the Jenkins EC2 instance after Terraform creates it.

---

## 2. Tech stack and why it is used

| Tool | Purpose in this project |
| --- | --- |
| Amazon Linux 2023 | Operating system for the Jenkins server |
| Jenkins | Runs the CI/CD pipeline defined in `jenkins/Jenkinsfile` |
| Maven | Builds and tests the Spring Boot application and creates a WAR file |
| Tomcat | Servlet container used inside the Docker image to run the WAR |
| SonarQube | Static code analysis and quality gate |
| JFrog Artifactory | Stores the built WAR artifact |
| Docker | Packages the application and Tomcat into one image |
| Docker Hub | Registry used by the pipeline to store the image |
| Ansible | Installs and configures Jenkins, Maven, Docker, kubectl, Helm, SonarQube and Artifactory |
| Terraform | Creates AWS infrastructure: VPC, EKS, EC2, IAM, security groups |
| Amazon EKS | Managed Kubernetes cluster that runs the application |
| Kubernetes | Runs and exposes the application pods |
| Helm | Installs the `kube-prometheus-stack` chart |
| Prometheus | Collects metrics from the cluster and the application |
| Grafana | Dashboards for the metrics collected by Prometheus |

---

## 3. Repository layout

```text
simple-jenkins/
├── README.md
├── Q&A.md
├── guide.md
├── .gitignore
├── .gitattributes
├── app/
│   ├── pom.xml
│   ├── Dockerfile
│   ├── sonar-project.properties
│   └── src/
│       ├── main/java/com/example/simpleapp/
│       │   ├── SimpleAppApplication.java
│       │   └── HelloController.java
│       ├── main/resources/application.properties
│       └── test/java/com/example/simpleapp/HelloControllerTest.java
├── jenkins/
│   └── Jenkinsfile
├── ansible/
│   ├── inventory.ini
│   ├── playbook.yml
│   └── files/docker-compose.yml
├── terraform/
│   ├── versions.tf
│   ├── variables.tf
│   ├── main.tf
│   ├── outputs.tf
│   └── terraform.tfvars.example
├── kubernetes/
│   ├── namespace.yaml
│   ├── deployment.yaml
│   ├── service.yaml
│   └── servicemonitor.yaml
└── helm/
    ├── monitoring-values.yaml
    └── install-monitoring.sh
```

---

## 4. Application

The application is a very small Spring Boot 3 application:

- `GET /` returns a small JSON status message.
- `GET /api/hello?name=DevOps` returns a personalised greeting.
- `GET /actuator/health` is used for health checks.
- `GET /actuator/health/liveness` and `/actuator/health/readiness` are used by Kubernetes probes.
- `GET /actuator/prometheus` exposes metrics in Prometheus format.

Maven builds the application as a **WAR** file. The WAR is copied into a Tomcat 10.1 Docker image.
This is why both Maven and Tomcat appear in the stack.

---

## 5. CI/CD pipeline stages

The pipeline is in `jenkins/Jenkinsfile`.

| Stage | What happens |
| --- | --- |
| Checkout | Jenkins pulls the latest code from GitHub |
| Build and Unit Test | `mvn clean package` compiles code and runs JUnit tests |
| SonarQube Analysis | Maven Sonar plugin uploads analysis to SonarQube |
| Quality Gate | Jenkins waits for SonarQube to return PASS/FAIL |
| Publish WAR to Artifactory | WAR is uploaded to Artifactory using `curl` |
| Build Docker Image | Docker builds an image containing Tomcat and the WAR |
| Push Docker Image | Image is pushed to Docker Hub with the build number as tag |
| Deploy to EKS | Jenkins applies Kubernetes manifests with the new image tag and waits for the rollout |

If the quality gate fails, the pipeline stops before the build is published or deployed.

---

## 6. What each file does

### Application

- `app/pom.xml`: Maven configuration, Spring Boot dependencies, WAR packaging and Java 17.
- `app/Dockerfile`: Tomcat 10.1 base image, copies `simple-app.war` as `ROOT.war`.
- `app/sonar-project.properties`: Tells the Sonar scanner where the source and test code are.
- `app/src/main/java/.../SimpleAppApplication.java`: Spring Boot entry point; extends
  `SpringBootServletInitializer` so the WAR can run on external Tomcat.
- `app/src/main/java/.../HelloController.java`: Two simple REST endpoints.
- `app/src/main/resources/application.properties`: Exposes the health and Prometheus endpoints.
- `app/src/test/java/.../HelloControllerTest.java`: Two small controller tests.

### CI/CD

- `jenkins/Jenkinsfile`: Declarative pipeline with all CI/CD stages.
- `ansible/playbook.yml`: Installs Jenkins, Java 17, Maven, Docker, Docker Compose, kubectl, Helm and
  the AWS CLI, adds the Jenkins user to the docker group and starts SonarQube/Artifactory.
- `ansible/inventory.ini`: Runs the playbook locally on the Jenkins EC2 instance.
- `ansible/files/docker-compose.yml`: SonarQube, PostgreSQL and Artifactory containers.

### Infrastructure

- `terraform/versions.tf`: Terraform and AWS provider versions.
- `terraform/variables.tf`: Inputs such as region, key pair and your IP address.
- `terraform/main.tf`: VPC, EKS cluster, node group, Jenkins IAM role, security group and EC2.
- `terraform/outputs.tf`: Useful URLs and commands printed after `terraform apply`.
- `terraform/terraform.tfvars.example`: Copy this to `terraform.tfvars` and edit the values.

### Kubernetes and monitoring

- `kubernetes/namespace.yaml`: Creates the `simple-app` namespace.
- `kubernetes/deployment.yaml`: Two replicas with readiness and liveness probes.
- `kubernetes/service.yaml`: Public LoadBalancer on port 80 forwarding to container port 8080.
- `kubernetes/servicemonitor.yaml`: Tells Prometheus to scrape `/actuator/prometheus`.
- `helm/monitoring-values.yaml`: Grafana LoadBalancer and Prometheus ServiceMonitor settings.
- `helm/install-monitoring.sh`: Installs or upgrades the `kube-prometheus-stack` release.

---

## 7. Monitoring flow

1. The application exposes JVM, HTTP and Spring Boot metrics on `/actuator/prometheus`.
2. The `ServiceMonitor` tells the Prometheus Operator to scrape the `simple-app` service.
3. Prometheus stores the samples.
4. Grafana uses Prometheus as its data source and shows dashboards.
5. Kubernetes and node metrics are collected by kube-state-metrics and node-exporter, which are
   installed automatically by the `kube-prometheus-stack` chart.

Useful checks:

```bash
kubectl -n monitoring get pods
kubectl -n monitoring get svc
kubectl -n simple-app get servicemonitor
```

---

## 8. Prerequisites

- AWS account with permission to create VPC, EC2, IAM and EKS resources
- Terraform installed on your Windows laptop
- AWS CLI installed and configured on your laptop
- An existing EC2 key pair in the target region
- GitHub account and a repository for this project
- Docker Hub account with a repository named `simple-app`
- SSH client (Windows 10/11 includes OpenSSH)
- Git Bash or PowerShell for the local commands

The complete step-by-step AWS procedure is in [`guide.md`](guide.md).
Interview questions and troubleshooting scenarios are in [`Q&A.md`](Q&A.md).

---

## 9. Quick start

```powershell
# 1. Push this project to GitHub first.

# 2. On your Windows laptop, inside the terraform folder, create and edit the variables file.
Copy-Item terraform.tfvars.example terraform.tfvars
# Set key_name and my_ip in terraform.tfvars.

# 3. Create the infrastructure.
terraform init
terraform plan -out=tfplan
terraform apply tfplan

# 4. SSH into the Jenkins EC2 instance printed by Terraform.
ssh -i simple-jenkins-key.pem ec2-user@<JENKINS_PUBLIC_IP>

# 5. On the Jenkins server, clone the repository and run Ansible.
git clone https://github.com/<your-user>/simple-jenkins.git
cd simple-jenkins/ansible
ansible-playbook -i inventory.ini playbook.yml
```

Then follow `guide.md` for Jenkins credentials, SonarQube webhook, the pipeline job and monitoring.

Before running the pipeline, update these values in `jenkins/Jenkinsfile`:

```groovy
DOCKERHUB_USER = 'yourdockerhubuser'
AWS_REGION     = 'us-east-1'
EKS_CLUSTER    = 'simple-eks'
```

---

## 10. Cost warning

This project creates resources that cost money while they exist:

- EKS control plane
- EC2 Jenkins instance
- EKS worker node
- NAT Gateway
- EBS volumes
- LoadBalancer services (application and Grafana)

A demo run may cost a few dollars per day. Destroy everything after practising:

```bash
kubectl delete -f kubernetes/
helm uninstall monitoring -n monitoring
cd terraform
terraform destroy
```

Always check the AWS Billing console after cleanup.

---

## 11. Why this is not production ready

- Terraform state is stored locally, not in S3 with DynamoDB locking.
- Jenkins runs on a single EC2 instance and is not highly available.
- Jenkins controller also runs builds; production should use agents.
- The Jenkins EC2 instance is in a public subnet.
- Security group access is limited to one public IP, but TLS is not configured.
- Docker Hub is used instead of a private registry such as ECR or Artifactory Docker repositories.
- Secrets are stored in Jenkins credentials, not AWS Secrets Manager or Vault.
- SonarQube and Artifactory run as single Docker containers with no backup.
- EKS has one node group and no autoscaling or pod disruption budgets.
- The application Service uses the built-in AWS load balancer integration instead of the AWS
  Load Balancer Controller and Ingress.
- There are no alerts, no resource quotas and no network policies.
- There is only one environment; production usually needs dev, staging and prod.

---

## 12. What I would add next

- Remote Terraform state in S3 with DynamoDB locking
- Jenkins agents and an autoscaling build fleet
- HTTPS with ACM and an Ingress or AWS Load Balancer Controller
- Private Jenkins subnet with access through a bastion or SSM Session Manager
- ECR or Artifactory Docker registry instead of Docker Hub
- SonarQube and Artifactory on managed infrastructure with backups
- Prometheus alert rules, Alertmanager and Grafana alert notifications
- Horizontal Pod Autoscaler and cluster autoscaler
- Trivy image scanning and dependency scanning
- Separate dev, staging and production values and environments

# Interview Q&A, Scenarios and Errors

This file is written to help you explain the project in an interview. It is not a replacement for
understanding the tools, but it gives short, structured answers you can expand on.

---

## Contents

1. Project overview
2. Linux
3. Jenkins
4. Maven and Tomcat
5. SonarQube
6. JFrog Artifactory
7. Docker
8. Ansible
9. Terraform
10. Kubernetes and EKS
11. Helm, Prometheus and Grafana
12. Scenario-based questions
13. Errors I faced and how I fixed them
14. Command cheat sheet

---

## 1. Project overview

### Q1. Explain the project end to end.

A developer pushes code to GitHub. Jenkins detects the change through a webhook or a manual build.
Jenkins builds the Spring Boot application with Maven, runs unit tests and sends the analysis to
SonarQube. If the quality gate passes, Jenkins uploads the WAR file to Artifactory, builds a Docker
image with Tomcat and the WAR, and pushes it to Docker Hub. Jenkins then updates the Kubernetes
Deployment in EKS to the new image tag and waits for the rollout. Prometheus scrapes the cluster and
the application metrics, and Grafana displays them.

### Q2. Why did you choose this architecture?

It separates the build platform from the runtime platform:

- Jenkins runs on EC2 because it is easy to install, troubleshoot and demonstrate.
- The application runs on EKS because that is the target production-like runtime.
- SonarQube and Artifactory run on the Jenkins host because this is a small demo and it avoids
  extra infrastructure cost.
- Terraform creates the infrastructure, Ansible configures the server and Jenkins performs the
  application delivery.

### Q3. What is the difference between Terraform and Ansible in this project?

Terraform is used for infrastructure provisioning: VPC, subnets, EC2, IAM and EKS. Ansible is used
for configuration management inside the already-created EC2 instance: installing packages, creating
files, enabling services and starting containers.

Terraform is declarative and stateful. Ansible is procedural but idempotent.

### Q4. What is the CI and what is the CD in this project?

CI is the build, test, SonarQube analysis and artifact/image publishing part. CD is the deployment
to EKS and the rollout status check. The pipeline deploys automatically after a successful build, so
this is a basic continuous deployment flow.

### Q5. How would you make this production ready?

Use remote Terraform state in S3 with DynamoDB locking, move Jenkins to private subnets, use
dedicated Jenkins agents, store images in ECR or Artifactory, add HTTPS and an Ingress, use the AWS
Load Balancer Controller, add backups for SonarQube and Artifactory, add alerts, add autoscaling and
separate dev, staging and production environments.

### Q6. How do you roll back a bad deployment?

Kubernetes keeps the previous ReplicaSet. Use:

```bash
kubectl -n simple-app rollout history deployment/simple-app
kubectl -n simple-app rollout undo deployment/simple-app
kubectl -n simple-app rollout status deployment/simple-app
```

A more production-like approach is to deploy immutable version tags and re-run the pipeline with the
previous image tag.

### Q7. How are secrets handled?

Jenkins credentials store the Docker Hub password, Artifactory password and SonarQube token. The
Jenkinsfile uses `withCredentials` and `withSonarQubeEnv`, so the secrets are injected only into the
required step and are masked in the logs.

For production I would use AWS Secrets Manager, SSM Parameter Store or HashiCorp Vault, and I would
use IAM roles instead of long-lived access keys.

---

## 2. Linux

### Q8. Why Amazon Linux?

It is the AWS-supported Linux distribution, works well with EC2, uses `dnf`, uses `systemd` and has
good AWS CLI and cloud-init support. It is a common choice for Jenkins and build servers on AWS.

### Q9. How do you check whether Jenkins is running?

```bash
systemctl status jenkins
journalctl -u jenkins -n 100 --no-pager
ss -tulnp | grep 8080
```

### Q10. How do you check disk usage and memory?

```bash
df -h
du -sh /var/lib/jenkins/*
free -m
top
```

### Q11. Jenkins says the disk is full. What do you do?

Check `df -h`. Common causes are old builds, old workspaces, archived artifacts and Docker images.
I would delete old builds in Jenkins, run a workspace cleanup, prune Docker with `docker system
prune`, and add a Jenkins log rotation or disk monitor.

### Q12. How do you check which process is using a port?

```bash
sudo ss -tulnp | grep :8080
sudo lsof -i :8080
```

### Q13. What does `chmod`, `chown` and `chgrp` do?

`chmod` changes permissions, `chown` changes the owner and `chgrp` changes the group. For example,
`sudo chown jenkins:jenkins /var/lib/jenkins` fixes ownership problems.

---

## 3. Jenkins

### Q14. What is a Jenkinsfile?

A Jenkinsfile is a pipeline definition stored in the repository. It makes the pipeline versioned and
reviewable like application code.

### Q15. Declarative vs scripted pipeline?

Declarative uses the `pipeline { }` structure with `agent`, `stages`, `steps` and `post`. It is easier
to read and is what this project uses. Scripted pipeline is Groovy with more flexibility but more
complexity.

### Q16. What are the main stages in your Jenkinsfile?

Checkout, Build and Unit Test, SonarQube Analysis, Quality Gate, Publish WAR to Artifactory, Build
Docker Image, Push Docker Image, Deploy to EKS.

### Q17. How does Jenkins authenticate to AWS and EKS?

The Jenkins EC2 instance has an IAM instance profile. The instance role has `eks:DescribeCluster`,
and Terraform creates an EKS access entry that gives the same role cluster administrator access.
Jenkins runs `aws eks update-kubeconfig`, and the AWS CLI uses the instance role automatically.

### Q18. How does Jenkins authenticate to Docker Hub and Artifactory?

Through Jenkins credentials with IDs `dockerhub-creds` and `artifactory-creds`. The pipeline uses
`withCredentials` to inject them at runtime.

### Q19. Why should Jenkins not run builds on the controller in production?

Builds consume CPU, memory and disk and can affect controller stability. Production Jenkins uses
agents. The controller should only schedule jobs and serve the UI/API.

### Q20. Webhook vs polling?

A webhook is triggered by GitHub immediately after a push. Polling makes Jenkins check the repository
periodically. Webhooks are faster and generate less load, but Jenkins must be reachable from GitHub.

### Q21. How do you back up Jenkins?

Back up the Jenkins home directory, especially `jobs/`, `credentials.xml`, `config.xml`, plugins and
the `secrets/` directory. Encrypt and restrict access to the backup because it contains credentials.

### Q22. How would you speed up this pipeline?

Use Jenkins agents, parallel stages, a Maven local repository cache, Docker layer caching, and avoid
rebuilding unchanged modules. Also keep the Jenkins workspace on fast storage.

### Q23. What is the `post` block?

It runs actions after stages, for example archiving artifacts on success or printing failure
information on failure. This project archives the WAR and prints a message.

---

## 4. Maven and Tomcat

### Q24. What is the difference between `mvn package`, `mvn install` and `mvn deploy`?

- `package` creates the artifact in `target/`.
- `install` puts the artifact into the local Maven repository (`~/.m2`).
- `deploy` uploads the artifact to a remote repository such as Artifactory.

This project runs `mvn clean package` and uploads the WAR to Artifactory with `curl`.

### Q25. What is the Maven build lifecycle?

The main phases are `validate`, `compile`, `test`, `package`, `verify`, `install` and `deploy`.
Running a phase runs all previous phases.

### Q26. Why is the packaging `war` and not `jar`?

The application is deployed to an external Tomcat container, and Tomcat runs WAR files. The project
also has `spring-boot-starter-tomcat` with `provided` scope, so the Tomcat libraries are supplied by
the container instead of being bundled inside the WAR.

### Q27. Why does the application extend `SpringBootServletInitializer`?

External Tomcat starts the application by reading `WEB-INF/web.xml` or the servlet initializer.
`SpringBootServletInitializer` tells Spring Boot how to start when it is deployed as a WAR.

### Q28. How does the WAR reach Tomcat in Docker?

The Dockerfile copies `target/simple-app.war` to `/usr/local/tomcat/webapps/ROOT.war`. Tomcat
automatically expands and deploys `ROOT.war` at the root context, so the application is available at
`/`, `/api/hello` and `/actuator/*`.

### Q29. Application returns 404 after deployment. What do you check?

Check that the WAR is inside the container, that it is named correctly, that Tomcat logs show a
successful deployment, that the context path is correct, and that the request reaches the correct
port. Use:

```bash
docker exec -it <container> ls -l /usr/local/tomcat/webapps
docker logs <container>
```

### Q30. How do you change the Tomcat port?

Change the connector port in `server.xml`, or run Tomcat on a different port with a property.
In this project the container port stays 8080 and Kubernetes maps the Service to it.

---

## 5. SonarQube

### Q31. What is SonarQube?

A code quality platform that analyses code for bugs, vulnerabilities, code smells, duplication and
test coverage. It also enforces a quality gate.

### Q32. What is a quality gate?

A set of conditions that code must pass, for example no new critical issues and coverage above a
threshold. The pipeline waits for the result and fails if the gate is not OK.

### Q33. How is SonarQube integrated with Jenkins?

The SonarQube server is configured in Jenkins under Manage Jenkins > System. The pipeline uses
`withSonarQubeEnv('sonar')` to inject the server URL and token, runs the Sonar Maven plugin, and then
uses
`waitForQualityGate()`.

### Q34. Why do you need a SonarQube webhook?

`waitForQualityGate` does not poll forever; SonarQube calls the Jenkins webhook when analysis is
finished. In this project the webhook is `http://localhost:8080/sonarqube-webhook/` because SonarQube
and Jenkins run on the same EC2 instance.

### Q35. Quality gate is failing. What do you do?

First check whether the failure is caused by new bugs, vulnerabilities or coverage. Fix the code or
add tests. Do not simply lower the gate unless the team agrees. The pipeline log and the SonarQube
project page show which condition failed.

### Q36. Does SonarQube need a database?

Yes for a real installation. This project runs SonarQube with PostgreSQL in Docker Compose. The old
embedded H2 database is not supported for normal use.

---

## 6. JFrog Artifactory

### Q37. Why use Artifactory when Docker Hub is already used?

They store different things in this project. Artifactory stores the Maven/WAR artifact, while Docker
Hub stores the container image. Artifactory can also store Docker images, but that requires extra
repository configuration.

### Q38. What is the benefit of an artifact repository?

It gives a single place to store versioned build outputs, with checksums, permissions, retention and
promotion between repositories. It also avoids rebuilding the same artifact for every environment.

### Q39. How does the pipeline upload the WAR?

It uses curl with Jenkins credentials and the Artifactory REST endpoint:

```bash
curl -f -u "$ART_USER:$ART_PASS" \
  -T app/target/simple-app.war \
  "http://localhost:8081/artifactory/example-repo-local/com/example/simple-app/$BUILD_NUMBER/simple-app-$BUILD_NUMBER.war"
```

### Q40. Artifactory returns 404 during upload. Why?

The repository name or path is wrong. In this project the repository is `example-repo-local`.
Check that the repository exists in Artifactory and that the URL uses port 8081 (the router), while
the UI uses port 8082.

### Q41. Artifactory returns 401 or 403. Why?

The credentials are wrong or the user does not have deploy permission on the repository. Check the
Jenkins credential and the Artifactory user permissions.

---

## 7. Docker

### Q42. What is the difference between an image and a container?

An image is an immutable filesystem and configuration template. A container is a running instance of
an image with its own process, network and writable layer.

### Q43. Explain your Dockerfile.

It starts from `tomcat:10.1-jdk17-temurin`, removes the default Tomcat web applications, copies the
built WAR as `ROOT.war`, exposes port 8080 and starts Tomcat with `catalina.sh run`.

### Q44. Why use a Tomcat base image?

It matches the target runtime (Tomcat), avoids installing Tomcat manually and makes the image simple
and predictable.

### Q45. How can the image be improved?

Use a multi-stage build, run as a non-root user, pin the base image by digest, add a health check and
scan the image with Trivy or Grype. A smaller runtime image could also be used.

### Q46. Docker build fails because `target/simple-app.war` is missing. Why?

The image is built from the Dockerfile inside `app/`, and the WAR is produced by Maven. Run the Maven
build first. Also make sure the build context is `app`, not the repository root.

### Q47. `permission denied while trying to connect to the Docker daemon socket`?

The Jenkins user is not in the `docker` group. Ansible adds it and restarts Jenkins. Verify with
`id jenkins` and `systemctl restart jenkins`.

### Q48. Docker push is denied. What do you check?

Check `docker login`, the image tag, the repository name and whether the Docker Hub account has
permission to push to that repository.

### Q49. What is `imagePullPolicy: Always`?

It tells Kubernetes to pull the image every time a pod starts. This is useful when the tag is reused,
such as `latest`. Production normally uses immutable tags and may use `IfNotPresent`.

---

## 8. Ansible

### Q50. Why use Ansible here?

Terraform creates the EC2 instance, but the instance still needs Jenkins, Maven, Docker, kubectl,
Helm and the supporting containers. Ansible installs and configures all of that in a repeatable way.

### Q51. What is idempotency?

Running the playbook again should produce the same result without duplicating work. Ansible modules
such as `dnf`, `systemd`, `file` and `copy` are idempotent. A raw `command` task is not automatically
idempotent, so it needs `creates` or `changed_when` where appropriate.

### Q52. What is an inventory?

The inventory lists the hosts Ansible manages. This project uses `localhost` with
`ansible_connection=local` because the playbook runs on the Jenkins server itself.

### Q53. What is `become: true`?

It tells Ansible to run tasks with privilege escalation, normally through sudo. Package installation
and service management need root.

### Q54. What is a handler?

A handler is a task that runs only when notified by another task. For example, the playbook notifies
`Restart Jenkins` after adding the Jenkins user to the docker group.

### Q55. How would you manage secrets in Ansible?

Use `ansible-vault`, or fetch secrets from AWS Secrets Manager or SSM Parameter Store at runtime.
Never commit plaintext passwords to the repository.

### Q56. The playbook fails at `dnf` with a lock error. What do you do?

Another package process is running, often cloud-init or the automatic update service. Wait and retry,
or stop the other process. In automation, add a retry or wait for the package manager lock.

---

## 9. Terraform

### Q57. What is Terraform state?

State maps the configuration to real AWS resources. It records resource IDs and attributes so
Terraform knows what exists and what needs to change.

### Q58. Why should state be remote in a team?

Local state causes conflicts and can be lost. Remote state with S3 and DynamoDB locking allows
multiple engineers to work safely without overwriting each other.

### Q59. What is `terraform plan`?

It compares the configuration, state and real infrastructure and shows what would be created,
changed or destroyed without making changes.

### Q60. What is drift?

Drift is a difference between the real infrastructure and the Terraform state/configuration, usually
caused by manual changes in the AWS console. `terraform plan` detects it.

### Q61. What does `terraform destroy` do?

It deletes all resources tracked in the state. The project's LoadBalancer services and Helm release
must be deleted first, otherwise the VPC or security groups may fail to delete.

### Q62. Why use private subnets for the EKS nodes?

Private subnets are not directly reachable from the internet. Nodes use the NAT Gateway for outbound
access such as pulling images.

### Q63. Why is there only one NAT Gateway?

It reduces cost for a demo. Production usually uses one NAT Gateway per availability zone for high
availability.

### Q64. How does the Jenkins EC2 instance get AWS permissions?

Through an IAM instance profile. No access keys are stored on the server. The role can describe the
EKS cluster and is granted Kubernetes access through an EKS access entry.

### Q65. How does the EKS module grant Jenkins cluster access?

The module creates an EKS access entry for the Jenkins IAM role and associates the
`AmazonEKSClusterAdminPolicy` with cluster scope. The old `aws-auth` ConfigMap method is not needed
in this project.

### Q66. Terraform init fails while downloading modules or providers. What do you check?

Check internet access, proxy settings, the Terraform registry status and the version constraints. Run
`terraform init -upgrade` if the lock file or module versions are stale.

### Q67. `terraform destroy` fails with a dependency violation. Why?

A resource outside Terraform, usually a Kubernetes LoadBalancer, still owns an ELB, security group or
network interface inside the VPC. Delete the Kubernetes Services of type LoadBalancer and the Helm
release, wait for the load balancers to disappear, then run `terraform destroy` again.

---

## 10. Kubernetes and EKS

### Q68. What is EKS?

Amazon Elastic Kubernetes Service is a managed Kubernetes control plane. AWS manages the API server,
etcd and control plane availability. You manage worker nodes and workloads, or use managed node
groups and Fargate.

### Q69. What is a managed node group?

A group of EC2 worker nodes whose lifecycle is managed by EKS. EKS handles the Auto Scaling group,
AMI updates and node registration, which reduces operational work.

### Q70. What is the difference between a Pod, Deployment and Service?

A Pod is the smallest deployable unit, usually one container. A Deployment manages ReplicaSets and
provides rolling updates and rollbacks. A Service provides a stable network endpoint and load
balances traffic to pods.

### Q71. Why does your Service use `type: LoadBalancer`?

It asks AWS to create an external load balancer and expose the application publicly. For production
I would use the AWS Load Balancer Controller with an Ingress and HTTPS.

### Q72. ClusterIP vs NodePort vs LoadBalancer?

- ClusterIP is internal to the cluster.
- NodePort exposes a port on every node.
- LoadBalancer creates a cloud load balancer and exposes the service externally.

### Q73. How does the application get its database or external dependencies?

This application has no database. If it needed one, I would use a managed service such as RDS and
store connection details in a Kubernetes Secret. The nodes use the NAT Gateway for outbound access.

### Q74. Readiness vs liveness probe?

A readiness probe decides whether a pod should receive traffic. A liveness probe decides whether the
container is unhealthy and should be restarted. The application uses Spring Boot health groups on
`/actuator/health/readiness` and `/actuator/health/liveness`.

### Q75. Why use two replicas?

It allows a rolling update without downtime and gives basic availability if one pod fails. For real
high availability, replicas should be spread across nodes and availability zones.

### Q76. How does a rolling update work here?

The Deployment uses `maxSurge: 1` and `maxUnavailable: 0`. Kubernetes creates a new pod, waits for it
to become ready, then removes an old pod, repeating until all pods use the new image.

### Q77. How do you check why a pod is failing?

```bash
kubectl -n simple-app get pods
kubectl -n simple-app describe pod <pod-name>
kubectl -n simple-app logs <pod-name>
kubectl -n simple-app get events --sort-by=.lastTimestamp
```

Then look at the pod status: `ImagePullBackOff`, `CrashLoopBackOff`, `Pending`, `OOMKilled`, or
readiness failures.

### Q78. What is `ImagePullBackOff`?

Kubernetes cannot pull the image. Common causes are a wrong image name or tag, a private repository
without an image pull secret, or a network problem reaching the registry.

### Q79. What is `CrashLoopBackOff`?

The container starts and exits repeatedly. Check the logs, the command/entrypoint, missing
environment variables, configuration errors, memory limits and application startup failures.

### Q80. What is `OOMKilled`?

The container exceeded its memory limit and the kernel killed it. Increase the memory limit, fix a
memory leak or tune the JVM heap.

### Q81. What is a namespace?

A logical partition inside a cluster used to group and isolate resources. This project uses
`simple-app` for the application and `monitoring` for the monitoring stack.

### Q82. How do you scale the application?

Manually with `kubectl scale deployment/simple-app --replicas=3`, or automatically with a Horizontal
Pod Autoscaler based on CPU or memory. The cluster also needs enough node capacity, which is where
the Cluster Autoscaler or Karpenter helps.

### Q83. How does RBAC work with EKS access entries?

EKS access entries map an IAM principal to Kubernetes permissions. This project maps the Jenkins IAM
role to the `AmazonEKSClusterAdminPolicy`. The EC2 role is the identity; there are no static
Kubernetes credentials.

---

## 11. Helm, Prometheus and Grafana

### Q84. Why use Helm?

Helm packages Kubernetes resources into a chart, supports values for different environments and
tracks releases, which makes upgrades and rollbacks easier than applying many YAML files manually.

### Q85. What is a Helm chart, release and values file?

A chart is the package of templates. A release is an installed instance of a chart. The values file
overrides chart defaults, such as the Grafana service type and Prometheus retention.

### Q86. What does `kube-prometheus-stack` install?

It installs the Prometheus Operator, Prometheus, Alertmanager, Grafana, node-exporter,
kube-state-metrics and the default dashboards and alert rules. This project disables Alertmanager to
keep the demo small.

### Q87. How does Prometheus discover the application?

The `ServiceMonitor` resource tells the Prometheus Operator to scrape the `simple-app` Service on
port `http` at `/actuator/prometheus`. The application exposes metrics through Micrometer's
Prometheus registry.

### Q88. Why is `serviceMonitorSelectorNilUsesHelmValues` set to false?

By default the chart's Prometheus only selects ServiceMonitors that carry the Helm release label.
Setting it to false makes Prometheus discover the ServiceMonitor in the `simple-app` namespace as
well.

### Q89. What metrics can you see from the application?

JVM memory and garbage collection, HTTP request counts and durations, Tomcat threads, system CPU,
and Spring Boot health-related metrics.

### Q90. How do you access Prometheus and Grafana?

Grafana is exposed with a LoadBalancer in this project. Prometheus is a ClusterIP service, so use
port forwarding:

```bash
kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-prometheus 9090:9090
```

Then open `http://localhost:9090`.

### Q91. Grafana shows no data. What do you check?

Check the Prometheus data source, whether the target is up under Prometheus > Status > Targets,
whether the ServiceMonitor exists and has the correct labels/namespace, whether the application
metrics endpoint works, and whether the Service port name matches the ServiceMonitor port name.

### Q92. What is the difference between Prometheus and Grafana?

Prometheus collects and stores time-series metrics and evaluates alert rules. Grafana queries
Prometheus and visualises the data in dashboards. Grafana does not collect metrics by itself.

### Q93. How would you add an alert?

Create a PrometheusRule with the desired expression, for example pod restarts or high CPU, and
enable Alertmanager with notification receivers such as email, Slack or PagerDuty.

---

## 12. Scenario-based questions

### Scenario 1: The pipeline is green but the application is still running the old version.

Check whether the Deployment received the correct image tag, whether the rollout completed, and
whether the pushed tag exists in the registry. A common cause is a tag that was not pushed, a wrong
Docker Hub username, or a Deployment selector/container name mismatch. Use:

```bash
kubectl -n simple-app get deployment simple-app -o jsonpath='{.spec.template.spec.containers[*].image}'
kubectl -n simple-app describe deployment simple-app
kubectl -n simple-app rollout status deployment/simple-app
```

### Scenario 2: The Quality Gate stage hangs and then times out.

The SonarQube webhook is missing or wrong, the Jenkins URL is wrong, or the token/server name does
not match. Verify the webhook at `http://localhost:8080/sonarqube-webhook/` on the Jenkins host, and
check that the Jenkins SonarQube server is named `sonar` to match the Jenkinsfile.

### Scenario 3: Jenkins cannot run Docker commands.

The Jenkins user is not in the docker group, or Jenkins was not restarted after the group change.
Check with `id jenkins`, add the group with Ansible, and restart Jenkins. Also check the Docker
service is running.

### Scenario 4: EKS returns `You must be logged in to the server (Unauthorized)`.

Check which IAM identity the AWS CLI is using on the Jenkins host with `aws sts get-caller-identity`.
Confirm the EKS access entry exists for that role and that the kubeconfig points to the correct
cluster. Regenerate it with `aws eks update-kubeconfig --region <region> --name simple-eks`.

### Scenario 5: Pods are stuck in `Pending`.

Check node capacity, taints and tolerations, resource requests, node selectors and whether the node
group has available nodes. `kubectl describe pod` shows the scheduler message.

### Scenario 6: Pods are in `ImagePullBackOff` after a successful push.

Check the full image name and tag in the Deployment, whether the Docker Hub repository is public or
requires `imagePullSecrets`, and whether the node can reach Docker Hub through the NAT Gateway.

### Scenario 7: The application LoadBalancer returns 502 or 504.

Check whether the pods are Ready, whether the Service targetPort matches the container port, whether
the readiness probe passes, and whether the load balancer target group health check is healthy. A
wrong container port or a failing readiness probe is the usual cause.

### Scenario 8: SonarQube container keeps restarting.

Check `docker logs` and the host memory. SonarQube's Elasticsearch requires
`vm.max_map_count=262144`; Ansible sets this. Also check that PostgreSQL is reachable and that the
host has enough memory.

### Scenario 9: `terraform destroy` fails because the VPC is still in use.

Delete the Kubernetes Service of type LoadBalancer and the Helm release first, wait for the ELBs and
ENIs to disappear, then destroy again. You can inspect leftover resources in the AWS console.

### Scenario 10: GitHub webhook does not trigger Jenkins.

The security group currently allows port 8080 only from your IP, so GitHub cannot reach Jenkins. For
a demo, trigger the build manually. For a webhook, make Jenkins reachable securely (HTTPS, reverse
proxy, or a temporary allowed range), configure the webhook URL, choose `application/json`, and
enable the GitHub hook trigger in the pipeline job.

### Scenario 11: Grafana has no application metrics but cluster metrics work.

The cluster exporters are probably fine, but the ServiceMonitor is not being discovered. Check the
ServiceMonitor labels, the Prometheus `serviceMonitorSelector`, the namespace, the Service port name
and the metrics path. Verify `http://<pod-ip>:8080/actuator/prometheus` from inside the cluster.

### Scenario 12: A new image breaks production and you need to recover quickly.

Use `kubectl rollout undo deployment/simple-app -n simple-app` or redeploy the previous known-good
tag. Then fix the pipeline or application and add a test or smoke check to prevent recurrence.

### Scenario 13: Jenkins runs out of disk during builds.

Clean old workspaces and builds, archive only necessary artifacts, prune unused Docker images, and
increase disk space or move the Jenkins home to a larger volume. Set build retention in the
Jenkinsfile, which this project does with `buildDiscarder`.

### Scenario 14: The build works locally but fails in Jenkins.

Check the Java version, Maven version, environment variables, file paths and permissions. Jenkins
runs as a different user and may not have the same tools on PATH. Check `mvn -v`, `java -version`
and `which docker` inside the Jenkins job.

### Scenario 15: You need zero-downtime deployment.

Use multiple replicas, readiness probes, `maxUnavailable: 0`, and a rolling update strategy. Test the
new version before shifting all traffic; in a more advanced setup, use a canary or blue-green
deployment.

---

## 13. Errors I faced and how I fixed them

These are realistic issues for this project. Use them as "errors I hit and debugged" examples.

### Error 1: `permission denied while trying to connect to the Docker daemon socket`

Cause: the Jenkins user was not in the docker group.

Fix:

```bash
sudo usermod -aG docker jenkins
sudo systemctl restart jenkins
```

The Ansible playbook now handles this and notifies a Jenkins restart handler.

### Error 2: Maven failed with `release version 17 not supported`

Cause: Jenkins or the shell was using an older Java version.

Fix: install Java 17, verify `java -version`, and make sure Jenkins uses Java 17. The Ansible
playbook installs `java-17-amazon-corretto-devel`.

### Error 3: Quality Gate stage timed out

Cause: the SonarQube webhook was not configured.

Fix: add the webhook `http://localhost:8080/sonarqube-webhook/` in SonarQube and confirm the Jenkins
server configuration uses the name `sonar`.

### Error 4: `401 Unauthorized` when uploading to Artifactory

Cause: wrong credentials or wrong repository permissions.

Fix: verify the Jenkins credential, log in to the Artifactory UI with the same user, and confirm the
user can deploy to `example-repo-local`.

### Error 5: `404 Not Found` during Artifactory upload

Cause: the repository did not exist or the URL used the wrong port.

Fix: use port 8081 for repository operations and 8082 for the UI, and confirm the repository name in
the Artifactory UI.

### Error 6: `ImagePullBackOff` in EKS

Cause: the Deployment referenced an image tag that was not pushed, or the image was in a private
repository without credentials.

Fix: check the pushed tag, update the Deployment with `kubectl set image`, and create an image pull
secret if the repository is private.

### Error 7: `You must be logged in to the server (Unauthorized)` from kubectl

Cause: the Jenkins IAM role had no EKS access entry, or the kubeconfig was generated for a different
cluster.

Fix: confirm the access entry in Terraform, check `aws sts get-caller-identity`, and regenerate the
kubeconfig with the right cluster name and region.

### Error 8: SonarQube exited with `max virtual memory areas vm.max_map_count [65530] is too low`

Cause: Elasticsearch requires a higher `vm.max_map_count`.

Fix: set it with sysctl and restart SonarQube. The Ansible playbook writes
`/etc/sysctl.d/99-sonarqube.conf` with `vm.max_map_count=262144`.

### Error 9: `terraform destroy` failed with `DependencyViolation`

Cause: Kubernetes LoadBalancer services or Helm created load balancers and security groups inside
the VPC.

Fix: delete the application Service, uninstall the Helm release, wait for the load balancers to be
removed, then run `terraform destroy` again.

### Error 10: GitHub webhook returned a timeout

Cause: the Jenkins security group allows port 8080 only from the administrator's IP.

Fix: use a manual build for the demo, or expose Jenkins through HTTPS with a reverse proxy and
update the webhook URL.

### Error 11: Jenkins could not find `mvn` or `kubectl`

Cause: the binary was not on the Jenkins user's PATH.

Fix: install the binary into `/usr/local/bin` with executable permissions, or configure a Jenkins
global tool. Verify with `sudo -u jenkins which mvn`.

### Error 12: The application returned 404 after the container started

Cause: the WAR was not copied to Tomcat, or the context path was wrong.

Fix: confirm `/usr/local/tomcat/webapps/ROOT.war` exists in the container and check the Tomcat logs
for deployment errors.

### Error 13: Grafana showed no application metrics

Cause: the ServiceMonitor was applied before the monitoring CRDs existed, or the selector did not
match.

Fix: install the monitoring stack first, then apply the ServiceMonitor. Check Prometheus targets and
the ServiceMonitor labels.

### Error 14: SonarQube or Artifactory was killed because the host ran out of memory

Cause: a `t3.large` host running Jenkins, SonarQube, PostgreSQL and Artifactory is close to its
memory limit.

Fix: use a larger instance type such as `t3.xlarge`, or move SonarQube and Artifactory to separate
hosts or managed services.

### Error 15: SSH returned `Permission denied (publickey)`

Cause: wrong key, wrong user, or incorrect key file permissions.

Fix: connect as `ec2-user`, use the matching `.pem` file, and restrict the key permissions. On
Windows, fix the ACL so only your user can read the key.

---

## 14. Command cheat sheet

### Jenkins and Linux

```bash
sudo systemctl status jenkins
sudo journalctl -u jenkins -n 100 --no-pager
sudo cat /var/lib/jenkins/secrets/initialAdminPassword
sudo -u jenkins id
df -h
free -m
ss -tulnp | grep 8080
```

### Maven

```bash
mvn -f app/pom.xml clean package
mvn -f app/pom.xml test
mvn -f app/pom.xml org.sonarsource.scanner.maven:sonar-maven-plugin:sonar
```

### Docker

```bash
docker build -t youruser/simple-app:1 -f app/Dockerfile app
docker run -p 8080:8080 youruser/simple-app:1
docker ps
docker logs <container>
docker exec -it <container> bash
docker system df
docker system prune -f
```

### Ansible

```bash
ansible --version
ansible-playbook -i inventory.ini playbook.yml
ansible-playbook -i inventory.ini playbook.yml --check
ansible-playbook -i inventory.ini playbook.yml --syntax-check
```

### Terraform

```bash
terraform init
terraform fmt
terraform validate
terraform plan -out=tfplan
terraform apply tfplan
terraform output
terraform destroy
terraform state list
```

### Kubernetes

```bash
aws eks update-kubeconfig --region us-east-1 --name simple-eks
kubectl get nodes
kubectl get pods -A
kubectl -n simple-app get pods,svc,deploy
kubectl -n simple-app describe pod <pod>
kubectl -n simple-app logs <pod>
kubectl -n simple-app rollout status deployment/simple-app
kubectl -n simple-app rollout undo deployment/simple-app
kubectl -n simple-app set image deployment/simple-app simple-app=user/simple-app:2
kubectl get events -A --sort-by=.lastTimestamp
```

### Helm and monitoring

```bash
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update
helm upgrade --install monitoring prometheus-community/kube-prometheus-stack -n monitoring -f helm/monitoring-values.yaml
helm list -A
helm uninstall monitoring -n monitoring
kubectl -n monitoring get pods,svc
kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-prometheus 9090:9090
```

### Useful PromQL examples

```promql
up
kube_pod_container_status_restarts_total
sum(rate(http_server_requests_seconds_count[5m])) by (uri)
jvm_memory_used_bytes
container_memory_working_set_bytes
```

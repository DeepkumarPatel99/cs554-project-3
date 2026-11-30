# Project 3: Reproducible Infrastructure with Terraform

Name: Deepkumar Patel
Course: CS 554 — Introduction to Cloud Computing

## Overview

In this project, I used Terraform and the Docker provider to run the supplied HTTP API with Redis. Terraform manages two containers, two image resources, a shared Docker bridge network, and a named Redis volume. I kept the supplied application code unchanged. The setup runs locally, so it does not need paid cloud services or cloud credentials.

## Prerequisites and versions

- Windows with Docker Desktop running Linux containers.
- Terraform CLI available on PATH.
- Permission to run Docker commands.
- Internet access for the initial provider and image downloads.
- curl for HTTP testing.
- A free local host port.

I tested the project with Terraform 1.17.2, Docker 29.8.0, and version 4.6.0 of the kreuzwerker/docker provider. The provider version is pinned to keep the setup consistent. The Terraform CLI and provider version output is saved in `evidence/Logs/23 tool versions.txt`. The images used are:

- API: `cs454-project3-api:1.0`, built locally from `app/Dockerfile`.
- API base image: `node:20-alpine`.
- Redis: `redis:7-alpine`.

I used explicit image tags rather than latest. These upstream tags can still change, so pinning the images by digest would make future builds more reproducible.

## Architecture

```mermaid
flowchart TD
    client["Local curl or browser"]
    subgraph network["Terraform-managed Docker bridge network"]
        api["HTTP API: port 3000"]
        redis["Redis: port 6379"]
        api -->|"Docker DNS and Redis requests"| redis
    end
    volume["Named Redis volume: /data"]
    client -->|"127.0.0.1:host_port"| api
    redis --> volume
```

The API is the only container with a published host port, and that port is bound to 127.0.0.1. The API reaches Redis by its container name over the shared network; Redis has no published host port. The bridge network connects the two containers and separates them from unrelated Docker networks. It is not configured as an internal-only network or as a cloud subnet.

## Reusable module

The root `main.tf` calls `modules/app_stack`, which holds the infrastructure code used by both dev and test. This lets me reuse the same implementation for both environments.

| Interface | Type | Meaning |
| --- | --- | --- |
| environment | string input | dev or test; used in resource names |
| host_port | number input | Integer local port from 1024 to 65535 |
| endpoint | string output | Usable local HTTP URL |

The module declares which Docker provider it needs and uses the provider configuration passed down from the root module.

## Environment configurations

| Configuration | Resource prefix | Host port |
| --- | --- | --- |
| environments/dev.tfvars.example | project3-dev | 8081 |
| environments/test.tfvars.example | project3-test | 8082 |

I first ran dev on port 8080, then changed it to 8081 for the controlled-change experiment. Dev and test run one at a time using the same root configuration and local state. Before applying the other environment, destroy the one that is currently running. Selecting a different variable file does not create a separate state.

## Reproduce the dev environment

Run these commands from the repository root in Windows Command Prompt:

```cmd
docker build -t cs454-project3-api:1.0 ./app
terraform init
terraform fmt -recursive
terraform validate
terraform plan -var-file="environments\dev.tfvars.example"
terraform apply -var-file="environments\dev.tfvars.example"
terraform output
curl http://127.0.0.1:8081
curl http://127.0.0.1:8081
terraform state list
```

When Terraform asks for confirmation, enter `yes`. Check that `redisCount` increases between requests and `redisError` is null. A 200 HTTP response by itself does not confirm that Redis is working, because the application also reports Redis errors in its JSON response. Referencing the Redis container name makes Terraform create Redis before the API, but container creation does not guarantee that Redis is ready to accept connections. If the first request reports a Redis error, try the HTTP request again after Redis has started. Each request opens a new Redis connection; the application does not retry within a single request.

## Controlled variable change

Once dev was running on port 8080, I changed `host_port` to 8081. The saved plan showed that this change required replacing the API container: 1 to add, 0 to change, and 1 to destroy. After applying the change, I tested http://127.0.0.1:8081 and received a successful response with `redisCount` 4 and `redisError` null. Redis and its volume were not replaced. The results are saved in `evidence/Logs/11 port change plan.txt` and `evidence/Logs/12 http new port.json`.

## State and persistence

The configuration defines how the infrastructure should be set up. Terraform state keeps track of the identities and attributes of the resources it manages, allowing Terraform to compare the configuration with the actual resources. My state list contained:

- API and Redis containers.
- API and Redis image resources.
- The shared network.
- The Redis volume.

For the persistence test, I replaced only the API:

```cmd
terraform plan -var-file="environments\dev.tfvars.example" -replace="module.app_stack.docker_container.api"
terraform apply -var-file="environments\dev.tfvars.example" -replace="module.app_stack.docker_container.api"
```

Before I replaced the API, `localCount` and `redisCount` were both 2. After replacement, `localCount` started again at 1, but `redisCount` continued to 3. The API hostname changed as well, while Redis and its named volume stayed intact. This shows that the counter survived replacement of the API. It does not establish durability across replacement of Redis itself. To test that separately, I would write a known counter value, make sure Redis had persisted it, replace only the Redis container while keeping its volume, and check the stored value and the next increment. Redis starts with appendonly enabled, but its default fsync behavior can still leave a small window in which data could be lost during an abrupt failure.

## Configuration drift experiment

I started with a baseline plan that reported no changes. I then changed the API restart policy manually, outside Terraform:

```cmd
docker update --restart=always project3-dev-api
```

I expected Terraform to detect the manual change and restore the provider-default policy of `no`. That is what the next plan showed: `restart` would change from `always` to `no`, with 0 to add, 1 to change, and 0 to destroy. I applied the configuration to restore the intended setting. Terraform updated the existing container in place. Afterward, Docker inspection returned `no`, and another Terraform plan reported no changes. The drift logs are saved in `evidence/Logs/13 before drift plan.txt` through `evidence/Logs/17 after drift plan.txt`, with screenshots in `evidence/Screenshots/`.

## Test environment

After destroying dev and verifying cleanup, I applied the test settings:

```cmd
terraform plan -var-file="environments\test.tfvars.example"
terraform apply -var-file="environments\test.tfvars.example"
curl http://127.0.0.1:8082
```

Terraform created six resources with `project3-test` names. The HTTP response showed the service as `project3-test`, with `redisCount` 1 and `redisError` null. This confirmed that the test environment worked using the same module as dev.

## Teardown and data cleanup

Use the variable file belonging to the active environment:

```cmd
terraform destroy -var-file="environments\dev.tfvars.example"
```

Or, when test is active:

```cmd
terraform destroy -var-file="environments\test.tfvars.example"
```

Enter `yes` to confirm the cleanup. Terraform destroy removes the containers, network, and named Redis volume. Deleting that volume also deletes the Redis data stored in it. The image resources are removed from Terraform state, but the images stay cached locally because `keep_locally` is true. I destroyed dev and test separately, and each operation reported six resources destroyed. At the end, the state list was empty, and the filtered Docker listings showed no matching containers, networks, or volumes.

## Terraform compared with Docker Compose

Docker Compose provides a convenient way to define and run a group of local containers. Terraform manages infrastructure through providers, tracked state, dependency references, and a plan/apply workflow. Both tools can describe containers, networks, and volumes. For this project, Terraform let me see the planned replacements and drift recovery before making changes. I used Terraform to provision the submitted stack.

## Cloud concept mappings

The table below shows how the local setup relates to cloud services. These are conceptual mappings; I did not deploy any cloud resources.

| Concept | Local implementation | AWS example | Azure example |
| --- | --- | --- | --- |
| Container workload | Docker containers | ECS tasks | Container Apps |
| Network isolation | Shared bridge network | VPC, subnets, security groups | VNet, subnets, network security groups |
| Persistent storage | Named Docker volume | EFS | Azure Files |
| External endpoint | API host-port mapping | Application Load Balancer | Container Apps ingress |

Cloud storage and networking have different capabilities and security models from this local setup. Moving to these services would therefore need additional design decisions rather than simply replacing resource names.

## State, secrets, and collaboration

For this project, I used one local state because dev and test run at different times. Running them concurrently would require separate state files or workspaces, different resource names, and different host ports. In a team, I would use a supported shared state backend with locking and access controls, review plans before applying them, and avoid simultaneous operations on the same state. This assignment does not require a remote backend. State files and saved binary plans can contain sensitive information. Marking a value sensitive hides it from some output, but the value can still be stored in state. Credentials and secret variable values should stay out of Git; this project uses nonsecret example settings. The repository should include `.terraform.lock.hcl` to preserve the provider selection, while excluding `.terraform/`, state files, saved binary plans, private variable files, and credentials.

## Sources and assistance

- Instructor-provided Project 3 assignment and starter package.
- Terraform documentation: https://developer.hashicorp.com/terraform/docs
- Docker provider documentation: https://registry.terraform.io/providers/kreuzwerker/docker/4.6.0/docs


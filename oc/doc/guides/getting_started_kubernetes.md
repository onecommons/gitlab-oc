---
title: Getting Started with Unfurl Cloud on Kubernetes
---

<div class="toc">

**On This Page**

 [[_TOC_]]
</div>

## Deploy your first application with Unfurl Cloud

Unfurl Cloud provides a catalog of **Application Blueprints**, which package together an application and the necessary configuration files to deploy it with your cloud provider. Our technology integrates with popular DevOps tools like Ansible and Terraform, and provides version control for your configurations and deployments so that you can review, recreate, and alter them as needed.

In this guide, you deploy [Ghost](https://ghost.org/) onto a Kubernetes cluster using Unfurl Cloud.

**Prerequisites:**

- A Kubernetes cluster whose API server Unfurl Cloud's deployment jobs can reach
- An Ingress controller whose load balancer has an IP address, not only a hostname
- A default [Ingress class](https://kubernetes.io/docs/concepts/services-networking/ingress/#default-ingress-class)
- A default storage class, for Ghost's data
- A TLS certificate for your domain, set as the default certificate of the Ingress controller
- `kubectl`, with permission to create namespaces and role bindings
- An SMTP server that accepts mail on port 587
- A DNS server for your domain

Ghost builds its links with `https://`. Unfurl Cloud does not request a certificate for Ghost on Kubernetes, so your Ingress controller must serve one.

## Create a service account

Give Unfurl Cloud its own [service account](https://kubernetes.io/docs/reference/access-authn-authz/service-accounts-admin/), limited to one namespace.

1. Create a namespace and a service account:

   ```shell
   kubectl create namespace unfurl
   kubectl create serviceaccount unfurl-cloud --namespace unfurl
   ```

1. Bind the built-in [`edit` role](https://kubernetes.io/docs/reference/access-authn-authz/rbac/#user-facing-roles) to the service account in that namespace:

   ```shell
   kubectl create rolebinding unfurl-cloud-edit --namespace unfurl \
     --clusterrole=edit --serviceaccount=unfurl:unfurl-cloud
   ```

1. Create a token that does not expire. A token from `kubectl create token` expires, and later deployments then fail.

   ```shell
   kubectl apply --namespace unfurl -f - <<EOF
   apiVersion: v1
   kind: Secret
   metadata:
     name: unfurl-cloud-token
     annotations:
       kubernetes.io/service-account.name: unfurl-cloud
   type: kubernetes.io/service-account-token
   EOF
   ```

1. Print the token:

   ```shell
   kubectl get secret unfurl-cloud-token --namespace unfurl \
     -o jsonpath='{.data.token}' | base64 --decode
   ```

1. Print the address of the API server:

   ```shell
   kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}'
   ```

1. Print the CA certificate of the API server:

   ```shell
   kubectl config view --raw --minify --flatten \
     -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' | base64 --decode
   ```

Anyone who has this token can read and change most resources in the `unfurl` namespace, including its secrets. To revoke the token, delete the `unfurl-cloud-token` secret.

## Create an environment

An **Environment** holds the settings and credentials for your deployments to a Kubernetes cluster.

1. Select **Dashboard** in the top bar, then select **Environments** in the left sidebar.
1. Select **Create New Environment**.
1. In **Environment Name**, enter a name. The name cannot begin with a number.
1. From the **Cloud Provider** list, select **Kubernetes**, then select **Next**.

![The Create New Environment dialog, with the Cloud Provider list open](../img/getting_started/create_environment.png)

## Add your credentials

Creating the environment does not ask for your credentials. Add them on the environment's page:

1. On the **Kubernetes** card, select **Edit**.
1. Fill in these fields:

   | Field | Value |
   |-------|-------|
   | **Kubernetes Cluster API Base URL** | The address of the API server |
   | **Authentication Token** | The token |
   | **CA certificate** | The certificate, including the `BEGIN` and `END` lines |
   | **namespace** | `unfurl` |

   ![The Kubernetes provider form, with example values](../img/getting_started/kubernetes_credentials.png)

   Do not change the **insecure** checkbox. It might look selected, but Unfurl Cloud verifies the certificate of the API server unless you change it.

1. Select **Save Changes**.

## Deploy Ghost

1. Select **Blueprints** in the top bar.
1. Scroll through the Application Blueprints and select **Ghost**.
1. In the **Available Deployment Blueprints** section, find **Kubernetes** and select **Deploy**.

   ![The Available Deployment Blueprints list for Ghost, with a Deploy button for each provider](../img/getting_started/deployment_blueprints.png)

1. Name your deployment.
1. From the **Select** dropdown list, select your environment, then select **Next**.

## Configure resources

1. Provide values for the **inputs**:

   - **Email Address**: the address Ghost sends email from.
   - **Subdomain**: the first part of your blog's address. The default is `ghost`.

1. Create **resources**.

   Deployment Blueprints are designed to dramatically reduce the time and effort required to deploy while still letting you customize your deployment. **Resources** make this possible. Each application blueprint lists the resources required to deploy that application, and each deployment blueprint gives you a flexible framework to fulfill those requirements in your environment (in this example, a Kubernetes environment).

   Under **Components** for Ghost, configure:

   - **Mail Server**: the mail server Ghost uses to send email.
   - **host**: where Ghost's container runs. Choose **PublicK8sContainerHost**.
   - The host's **DNS**. Select **Create** and follow the prompts for your DNS server.

   To configure these resources, select **Create** next to the resource name and follow the prompts. To use a resource that already exists, select **Connect**.

![The Ghost form for Kubernetes, with host and Mail Server under Components](../img/getting_started/configure_components_kubernetes.png)

When you have provided the required inputs for a resource, you see a green check mark next to the resource's name. After every required resource has a green check mark, you are ready to deploy.

![The completed Ghost form, with a green check mark next to each component](../img/getting_started/kubernetes_completed_form.png)

## Deploy and open Ghost

1. Select **Deploy**. Unfurl Cloud opens the page for your deployment and shows the job log.

   ![The end of the completed Ghost form, with the Deploy button at the bottom right](../img/getting_started/kubernetes_deploy.png)

1. When the deployment finishes, select **Open Live App**.

<!-- SCREENSHOT: oc/doc/img/getting_started/deployment_result.png: deployment page of a finished Ghost deployment, with the Open Live App button -->

To find your deployment later, select **Dashboard** in the top bar, then select **Deployments** in the left sidebar.

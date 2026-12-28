---
title: Getting Started with Unfurl Cloud on GCP
---

<div class="toc">

**On This Page**

 [[_TOC_]]
</div>

## Deploy your first application with Unfurl Cloud

Unfurl Cloud provides a catalog of **Application Blueprints**, which package together an application and the necessary configuration files to deploy it with your cloud provider. Our technology integrates with popular DevOps tools like Ansible and Terraform, and provides version control for your configurations and deployments so that you can review, recreate, and alter them as needed.

In this guide, you deploy [Ghost](https://ghost.org/) onto Google Cloud Platform (GCP) using Unfurl Cloud.

**Prerequisites:**

- A [Google Cloud project](https://cloud.google.com/resource-manager/docs/creating-managing-projects) with billing enabled
- The [`default` network](https://cloud.google.com/vpc/docs/vpc) in that project
- The [Google Cloud CLI](https://cloud.google.com/sdk/docs/install), signed in as an owner of the project
- An SMTP server that accepts mail on port 587

**Optional:** A DNS server of your own

## Prepare your Google Cloud project

You can connect with a service account key or by signing in with Google.

| Method | Access it gives |
|--------|-----------------|
| Service account key | The roles you grant to the service account |
| Sign in with Google | Unfurl Cloud creates a service account with the **Owner** role on the project, and stores its key |

To limit access, use a key.

1. Enable the Compute Engine API. Replace `<project-id>` with your project ID:

   ```shell
   gcloud services enable compute.googleapis.com --project <project-id>
   ```

To use Sign in with Google, also enable these APIs, then skip the remaining steps:

```shell
gcloud services enable iam.googleapis.com cloudresourcemanager.googleapis.com \
  --project <project-id>
```

To use a key:

1. [Create a service account](https://cloud.google.com/iam/docs/service-accounts-create):

   ```shell
   gcloud iam service-accounts create unfurl-cloud --project <project-id>
   ```

1. Grant it these [Compute Engine roles](https://cloud.google.com/compute/docs/access/iam), for instances, firewall rules, and IP addresses:

   ```shell
   for role in compute.instanceAdmin.v1 compute.securityAdmin compute.publicIpAdmin; do
     gcloud projects add-iam-policy-binding <project-id> --role "roles/$role" \
       --member serviceAccount:unfurl-cloud@<project-id>.iam.gserviceaccount.com
   done
   ```

1. [Create a key](https://cloud.google.com/iam/docs/keys-create-delete) for the service account:

   ```shell
   gcloud iam service-accounts keys create unfurl-cloud-key.json \
     --iam-account unfurl-cloud@<project-id>.iam.gserviceaccount.com
   ```

Anyone who has the key file can create, change, and delete the instances, firewall rules, and IP addresses in the project. Keep the file private. Some organizations [block service account keys](https://cloud.google.com/resource-manager/docs/organization-policy/restricting-service-accounts).

## Create an environment

An **Environment** holds the settings and credentials for your deployments to Google Cloud Platform (GCP).

1. Select **Dashboard** in the top bar, then select **Environments** in the left sidebar.
1. Select **Create New Environment**.
1. In **Environment Name**, enter a name. The name cannot begin with a number.
1. From the **Cloud Provider** list, select **Google Cloud Platform**, then select **Next**.

![The Create New Environment dialog, with the Cloud Provider list open](../img/getting_started/create_environment.png)

## Add your credentials

After you select **Next**, the environment's page shows **Authenticate your Google Cloud Platform Account**. To change these credentials later, select **Edit** on the **Google Cloud Platform** card of the environment's page.

![The Google Cloud account page, with buttons to sign in with Google or upload a service account key](../img/getting_started/gcp_credentials.png)

### Upload a service account key

1. Select **Upload Service Account Key** and choose your key file.
1. Select a **Zone**.
1. Select **Save**.

### Sign in with Google

1. Select the Google sign-in button and allow access.
1. From **Google Cloud Platform project**, select your project.
1. Select a **Zone**.
1. Select **Save**.

After you save, Unfurl Cloud runs a deployment that creates the service account. Wait a few minutes for it to finish before you deploy Ghost.

## Deploy Ghost

1. Select **Blueprints** in the top bar.
1. Scroll through the Application Blueprints and select **Ghost**.
1. In the **Available Deployment Blueprints** section, find **Google Cloud Platform - Compute Engine** and select **Deploy**.

   ![The Available Deployment Blueprints list for Ghost, with a Deploy button for each provider](../img/getting_started/deployment_blueprints.png)

1. Name your deployment.
1. From the **Select** dropdown list, select your environment, then select **Next**.

## Configure resources

1. Provide values for the **inputs**:

   - **Email Address**: the address Ghost sends email from.
   - **Subdomain**: the first part of your blog's address. The default is `ghost`.

1. Create **resources**.

   Deployment Blueprints are designed to dramatically reduce the time and effort required to deploy while still letting you customize your deployment. **Resources** make this possible. Each application blueprint lists the resources required to deploy that application, and each deployment blueprint gives you a flexible framework to fulfill those requirements in your environment (in this example, a GCP environment).

   Under **Components** for Ghost, configure:

   - **Compute**: the virtual machine Ghost runs on. Enter its **CPUs**, **Memory** in MB (at least 1000), and **Storage** in GB.
   - **Mail Server**: the mail server Ghost uses to send email.
   - **DNS**: select **Connect** and choose **Unfurl Cloud DNS**, or select **Create** to use your own DNS server.

   To configure these resources, select **Create** next to the resource name and follow the prompts. To use a resource that already exists, select **Connect**.

![The Ghost form, with Compute, DNS, and Mail Server under Components](../img/getting_started/configure_components.png)

When you have provided the required inputs for a resource, you see a green check mark next to the resource's name. After every required resource has a green check mark, you are ready to deploy.

![The completed Ghost form, with a green check mark next to each component](../img/getting_started/gcp_completed_form.png)

## Deploy and open Ghost

1. Select **Deploy**. Unfurl Cloud opens the page for your deployment and shows the job log.

   ![The end of the completed Ghost form, with the Deploy button at the bottom right](../img/getting_started/gcp_deploy.png)

1. When the deployment finishes, select **Open Live App**.

<!-- SCREENSHOT: oc/doc/img/getting_started/deployment_result.png: deployment page of a finished Ghost deployment, with the Open Live App button -->

To find your deployment later, select **Dashboard** in the top bar, then select **Deployments** in the left sidebar.

---
title: Getting Started with Unfurl Cloud on DigitalOcean
---

<div class="toc">

**On This Page**

 [[_TOC_]]
</div>

## Deploy your first application with Unfurl Cloud

Unfurl Cloud provides a catalog of **Application Blueprints**, which package together an application and the necessary configuration files to deploy it with your cloud provider. Our technology integrates with popular DevOps tools like Ansible and Terraform, and provides version control for your configurations and deployments so that you can review, recreate, and alter them as needed.

In this guide, you deploy [Ghost](https://ghost.org/) onto DigitalOcean using Unfurl Cloud.

**Prerequisites:**

- DigitalOcean account
- An SMTP server that accepts mail on port 587

**Optional:** A DNS server of your own

DigitalOcean [blocks outbound SMTP ports](https://docs.digitalocean.com/support/why-is-smtp-blocked/), including 587, on Droplets by default. Ghost sends mail on port 587. It cannot send email from a Droplet while the block applies to your account.

## Create a DigitalOcean access token

[Create a personal access token](https://docs.digitalocean.com/reference/api/create-personal-access-token/) with **Custom Scopes**. Select these [scopes](https://docs.digitalocean.com/reference/api/scopes/):

| Resource | Scopes |
|----------|--------|
| `droplet` | `create`, `read`, `update`, `delete` |
| `firewall` | `create`, `read`, `update`, `delete` |
| `actions`, `image`, `regions`, `sizes`, `snapshot`, `vpc` | `read` |
| `ssh_key` | `read`, only if you set an SSH key name on the instance |

Anyone who has this token can create, change, and delete the Droplets and firewalls in your team, not only the ones Unfurl Cloud creates. Copy the token when DigitalOcean shows it. If the token expires, create a new one and update your environment.

## Create an environment

An **Environment** holds the settings and credentials for your deployments to DigitalOcean.

1. Select **Dashboard** in the top bar, then select **Environments** in the left sidebar.
1. Select **Create New Environment**.
1. In **Environment Name**, enter a name. The name cannot begin with a number.
1. From the **Cloud Provider** list, select **Digital Ocean**, then select **Next**.

![The Create New Environment dialog, with the Cloud Provider list open](../img/getting_started/create_environment.png)

## Add your credentials

Creating the environment does not ask for your token. Add it on the environment's page:

1. On the **Digital Ocean** card, select **Edit**.
1. In **DIGITALOCEAN_TOKEN**, paste your token.

   ![The Digital Ocean provider form](../img/getting_started/digitalocean_credentials.png)

1. Leave the **SPACES** fields empty. Ghost does not use Spaces object storage.
1. Select **Save Changes**.

## Deploy Ghost

1. Select **Blueprints** in the top bar.
1. Scroll through the Application Blueprints and select **Ghost**.
1. In the **Available Deployment Blueprints** section, find **Digital Ocean** and select **Deploy**.

   ![The Available Deployment Blueprints list for Ghost, with a Deploy button for each provider](../img/getting_started/deployment_blueprints.png)

1. Name your deployment.
1. From the **Select** dropdown list, select your environment, then select **Next**.

## Configure resources

1. Provide values for the **inputs**:

   - **Email Address**: the address Ghost sends email from.
   - **Subdomain**: the first part of your blog's address. The default is `ghost`.

1. Create **resources**.

   Deployment Blueprints are designed to dramatically reduce the time and effort required to deploy while still letting you customize your deployment. **Resources** make this possible. Each application blueprint lists the resources required to deploy that application, and each deployment blueprint gives you a flexible framework to fulfill those requirements in your environment (in this example, a DigitalOcean environment).

   Under **Components** for Ghost, configure:

   - **Compute**: the virtual machine Ghost runs on. Enter its **CPUs**, **Memory** in MB (at least 1000), and **Storage** in GB.
   - **Mail Server**: the mail server Ghost uses to send email.
   - **DNS**: select **Connect** and choose **Unfurl Cloud DNS**, or select **Create** to use your own DNS server.

   Unfurl Cloud creates the Droplet in the `nyc1` region.

   To configure these resources, select **Create** next to the resource name and follow the prompts. To use a resource that already exists, select **Connect**.

![The Ghost form, with Compute, DNS, and Mail Server under Components](../img/getting_started/configure_components.png)

When you have provided the required inputs for a resource, you see a green check mark next to the resource's name. After every required resource has a green check mark, you are ready to deploy.

![The completed Ghost form, with a green check mark next to each component](../img/getting_started/digitalocean_completed_form.png)

## Deploy and open Ghost

1. Select **Deploy**. Unfurl Cloud opens the page for your deployment and shows the job log.

   ![The end of the completed Ghost form, with the Deploy button at the bottom right](../img/getting_started/digitalocean_deploy.png)

1. When the deployment finishes, select **Open Live App**.

<!-- SCREENSHOT: oc/doc/img/getting_started/deployment_result.png: deployment page of a finished Ghost deployment, with the Open Live App button -->

To find your deployment later, select **Dashboard** in the top bar, then select **Deployments** in the left sidebar.

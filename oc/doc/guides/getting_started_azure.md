---
title: Getting Started with Unfurl Cloud on Azure
---

<div class="toc">

**On This Page**

 [[_TOC_]]
</div>

## Deploy your first application with Unfurl Cloud

Unfurl Cloud provides a catalog of **Application Blueprints**, which package together an application and the necessary configuration files to deploy it with your cloud provider. Our technology integrates with popular DevOps tools like Ansible and Terraform, and provides version control for your configurations and deployments so that you can review, recreate, and alter them as needed.

In this guide, you deploy [Ghost](https://ghost.org/) onto Microsoft Azure using Unfurl Cloud.

**Prerequisites:**

- An Azure subscription where you can create service principals and assign roles
- The [Azure CLI](https://learn.microsoft.com/en-us/cli/azure/install-azure-cli), signed in to that subscription
- An SMTP server that accepts mail on port 587

**Optional:** A DNS server of your own

## Prepare your Azure subscription

Unfurl Cloud deploys into a resource group, virtual network, and subnet that already exist.

1. Create them, or choose existing ones. The virtual network must be in the resource group. Replace `eastus` with your preferred region:

   ```shell
   az group create --name unfurl-rg --location eastus
   az network vnet create --resource-group unfurl-rg --name unfurl-vnet \
     --address-prefixes 10.0.0.0/16 --subnet-name default --subnet-prefixes 10.0.0.0/24
   ```

1. Find your [subscription ID](https://learn.microsoft.com/en-us/azure/azure-portal/get-subscription-tenant-id):

   ```shell
   az account show --query id --output tsv
   ```

1. [Create a service principal](https://learn.microsoft.com/en-us/cli/azure/azure-cli-sp-tutorial-1) that can manage only that resource group:

   ```shell
   az ad sp create-for-rbac --name unfurl-cloud --role Contributor \
     --scopes /subscriptions/<subscription-id>/resourceGroups/unfurl-rg
   ```

   Save the `appId`, `password`, and `tenant` values from the output.

1. Give the service principal read access to the subscription. Unfurl Cloud needs it to look up virtual machine sizes and images:

   ```shell
   az role assignment create --assignee <appId> --role Reader \
     --scope /subscriptions/<subscription-id>
   ```

With these two [built-in roles](https://learn.microsoft.com/en-us/azure/role-based-access-control/built-in-roles), anyone who has the secret can read every resource in the subscription. They can create, change, and delete resources in the `unfurl-rg` resource group.

These roles do not let the service principal register [resource providers](https://learn.microsoft.com/en-us/azure/azure-resource-manager/troubleshooting/error-register-resource-provider). Register the ones this deployment uses with your own account:

```shell
az provider register --namespace Microsoft.Compute
az provider register --namespace Microsoft.Network
```

## Create an environment

An **Environment** holds the settings and credentials for your deployments to Microsoft Azure.

1. Select **Dashboard** in the top bar, then select **Environments** in the left sidebar.
1. Select **Create New Environment**.
1. In **Environment Name**, enter a name. The name cannot begin with a number.
1. From the **Cloud Provider** list, select **Azure**, then select **Next**.

![The Create New Environment dialog, with the Cloud Provider list open](../img/getting_started/create_environment.png)

## Add your credentials

Creating the environment does not ask for your credentials. Add them on the environment's page:

1. On the **Azure** card, select **Edit**.
1. Fill in these fields:

   ![The Azure provider form, with example values](../img/getting_started/azure_credentials.png)

   | Field | Value |
   |-------|-------|
   | **Resource Group** | `unfurl-rg`, or your resource group |
   | **Virtual Network** | `unfurl-vnet`, or your virtual network |
   | **Subnet** | `default`, or your subnet |
   | **Client ID** | The `appId` value |
   | **Tenant** | The `tenant` value |
   | **Azure Subscription** | Your subscription ID |
   | **Client Secret** | The `password` value |

   Leave **endpoint_hostname** empty.

1. Select **Save Changes**.
1. On the **Variables** tab of the same page, add a variable with the key `ARM_SKIP_PROVIDER_REGISTRATION` and the value `true`. Set its visibility to **Visible**. A masked value must have at least 8 characters.

   Without it, Terraform tries to register every provider it supports, which these roles do not allow.

## Deploy Ghost

1. Select **Blueprints** in the top bar.
1. Scroll through the Application Blueprints and select **Ghost**.
1. In the **Available Deployment Blueprints** section, find **Azure** and select **Deploy**.

   ![The Available Deployment Blueprints list for Ghost, with a Deploy button for each provider](../img/getting_started/deployment_blueprints.png)

1. Name your deployment.
1. From the **Select** dropdown list, select your environment, then select **Next**.

## Configure resources

1. Provide values for the **inputs**:

   - **Email Address**: the address Ghost sends email from.
   - **Subdomain**: the first part of your blog's address. The default is `ghost`.

1. Create **resources**.

   Deployment Blueprints are designed to dramatically reduce the time and effort required to deploy while still letting you customize your deployment. **Resources** make this possible. Each application blueprint lists the resources required to deploy that application, and each deployment blueprint gives you a flexible framework to fulfill those requirements in your environment (in this example, an Azure environment).

   Under **Components** for Ghost, configure:

   - **Compute**: the virtual machine Ghost runs on. Enter its **CPUs**, **Memory** in MB (at least 1000), and **Storage** in GB.
   - **Mail Server**: the mail server Ghost uses to send email.
   - **DNS**: select **Connect** and choose **Unfurl Cloud DNS**, or select **Create** to use your own DNS server.

   To configure these resources, select **Create** next to the resource name and follow the prompts. To use a resource that already exists, select **Connect**.

![The Ghost form, with Compute, DNS, and Mail Server under Components](../img/getting_started/configure_components.png)

When you have provided the required inputs for a resource, you see a green check mark next to the resource's name. After every required resource has a green check mark, you are ready to deploy.

![The completed Ghost form, with a green check mark next to each component](../img/getting_started/azure_completed_form.png)

## Deploy and open Ghost

1. Select **Deploy**. Unfurl Cloud opens the page for your deployment and shows the job log.

   ![The end of the completed Ghost form, with the Deploy button at the bottom right](../img/getting_started/azure_deploy.png)

1. When the deployment finishes, select **Open Live App**.

<!-- SCREENSHOT: oc/doc/img/getting_started/deployment_result.png: deployment page of a finished Ghost deployment, with the Open Live App button -->

To find your deployment later, select **Dashboard** in the top bar, then select **Deployments** in the left sidebar.

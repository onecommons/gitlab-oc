---
title: Getting Started with Unfurl Cloud on AWS
---

<div class="toc">

**On This Page**

 [[_TOC_]]
</div>

## Deploy your first application with Unfurl Cloud

Unfurl Cloud provides a catalog of **Application Blueprints**, which package together an application and the necessary configuration files to deploy it with your cloud provider. Our technology integrates with popular DevOps tools like Ansible and Terraform, and provides version control for your configurations and deployments so that you can review, recreate, and alter them as needed.

In this guide, you deploy [Ghost](https://ghost.org/) onto Amazon Web Services (AWS) using Unfurl Cloud.

**Prerequisites:**

- An AWS account where you can create IAM users or roles
- A [default VPC](https://docs.aws.amazon.com/vpc/latest/userguide/default-vpc.html) in the region you deploy to
- An SMTP server that accepts mail on port 587

**Optional:** A DNS server of your own

## Choose how Unfurl Cloud signs in to AWS

| Method | What you create | Access it gives |
|--------|-----------------|-----------------|
| Access key | An IAM user and its access key | The policies you attach to the user |
| Role you create | An IAM role that Unfurl Cloud assumes | The policies you attach to the role |
| Role from AWS stack | A CloudFormation stack that creates the role | Full access to your AWS account |

Unfurl Cloud creates an EC2 instance and a security group for Ghost. The AWS managed policy `AmazonEC2FullAccess` covers these. It gives access to every EC2 resource in the account.

For an access key, [create an IAM user](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_users_create.html), attach `AmazonEC2FullAccess`, and [create an access key](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_credentials_access-keys.html) for the user. Anyone who has the key has the user's access until you deactivate the key.

For a role, you do the steps in AWS while you add your credentials.

## Create an environment

An **Environment** holds the settings and credentials for your deployments to Amazon Web Services (AWS).

1. Select **Dashboard** in the top bar, then select **Environments** in the left sidebar.
1. Select **Create New Environment**.
1. In **Environment Name**, enter a name. The name cannot begin with a number.
1. From the **Cloud Provider** list, select **Amazon Web Services**, then select **Next**.

![The Create New Environment dialog, with the Cloud Provider list open](../img/getting_started/create_environment.png)

## Add your credentials

After you select **Next**, the environment's page shows **Authenticate your AWS Account**. To change these credentials later, select **Edit** on the **Amazon Web Services** card of the environment's page.

1. From **Select your Region**, select the region to deploy to.
1. Under **Select an authentication method**, select a method and follow its steps.

![The AWS account page, with the list of authentication methods open](../img/getting_started/aws_credentials.png)

### Enter your AWS Access Key

1. In **AWS Access key ID** and **AWS Secret access key**, enter the values of your access key.
1. Select **Save**.

### Create a Role ARN manually

1. In the AWS console, [create a role for another AWS account](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_roles_create_for-user.html).
1. For the account ID, enter the **Account ID** that Unfurl Cloud shows.
1. Select **Require external ID** and enter the **External ID** that Unfurl Cloud shows.
1. Attach `AmazonEC2FullAccess`, and name the role. Use only letters, numbers, and hyphens in the name.
1. Copy the role's ARN into **Enter your Role ARN**, then select **Save**.

### Create a Role ARN using AWS stack

The role this stack creates can do anything in your AWS account. Use one of the other methods to limit access.

1. In **Role Name**, keep the default or enter a name that has only letters, numbers, and hyphens.
1. Select **Create Stack**. The AWS console opens.
1. In the AWS console, select the acknowledgment checkbox, then select **Create Stack**.
1. When the stack is complete, copy the role ARN from its **Outputs** tab.
1. In Unfurl Cloud, paste the ARN, then select **Save**.

## Deploy Ghost

1. Select **Blueprints** in the top bar.
1. Scroll through the Application Blueprints and select **Ghost**.
1. In the **Available Deployment Blueprints** section, find **Amazon Web Services - EC2** and select **Deploy**.

   ![The Available Deployment Blueprints list for Ghost, with a Deploy button for each provider](../img/getting_started/deployment_blueprints.png)

1. Name your deployment.
1. From the **Select** dropdown list, select your environment, then select **Next**.

## Configure resources

1. Provide values for the **inputs**:

   - **Email Address**: the address Ghost sends email from.
   - **Subdomain**: the first part of your blog's address. The default is `ghost`.

1. Create **resources**.

   Deployment Blueprints are designed to dramatically reduce the time and effort required to deploy while still letting you customize your deployment. **Resources** make this possible. Each application blueprint lists the resources required to deploy that application, and each deployment blueprint gives you a flexible framework to fulfill those requirements in your environment (in this example, an AWS environment).

   Under **Components** for Ghost, configure:

   - **Compute**: the virtual machine Ghost runs on. Enter its **CPUs**, **Memory** in MB (at least 1000), and **Storage** in GB.
   - **Mail Server**: the mail server Ghost uses to send email.
   - **DNS**: select **Connect** and choose **Unfurl Cloud DNS**, or select **Create** to use your own DNS server.

   To configure these resources, select **Create** next to the resource name and follow the prompts. To use a resource that already exists, select **Connect**.

![The Ghost form, with Compute, DNS, and Mail Server under Components](../img/getting_started/configure_components.png)

When you have provided the required inputs for a resource, you see a green check mark next to the resource's name. After every required resource has a green check mark, you are ready to deploy.

![The completed Ghost form, with a green check mark next to each component](../img/getting_started/aws_completed_form.png)

## Deploy and open Ghost

1. Select **Deploy**. Unfurl Cloud opens the page for your deployment and shows the job log.

   ![The end of the completed Ghost form, with the Deploy button at the bottom right](../img/getting_started/aws_deploy.png)

1. When the deployment finishes, select **Open Live App**.

<!-- SCREENSHOT: oc/doc/img/getting_started/deployment_result.png: deployment page of a finished Ghost deployment, with the Open Live App button -->

To find your deployment later, select **Dashboard** in the top bar, then select **Deployments** in the left sidebar.

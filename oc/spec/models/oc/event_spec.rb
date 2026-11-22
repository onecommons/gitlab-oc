# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Event, '(OC blueprint deployments)', feature_category: :continuous_delivery do
  let_it_be(:blueprint) { create(:project, :public) }
  let_it_be(:private_dashboard) { create(:project, :private) }
  let_it_be(:public_dashboard) { create(:project, :public) }
  let_it_be(:deployer) { create(:user, developer_of: [private_dashboard, public_dashboard]) }
  let_it_be(:private_event) { deploy(private_dashboard) }
  let_it_be(:public_event) { deploy(public_dashboard) }

  def deploy(dashboard)
    deployment = OC::Environments::BlueprintDeployment.create!(
      blueprint_project: blueprint, deployed_project: dashboard, finished_at: Time.current)
    EventCreateService.new.oc_deploy_blueprint(deployment, deployer)
  end

  it 'is a created event on the dashboard that names itself a deployment', :aggregate_failures do
    expect(private_event).to be_oc_blueprint_deployment
    expect(private_event.project).to eq(private_dashboard)
    expect(private_event.action_name).to eq('oc_deployed')
  end

  describe '#visible_to_user?' do
    let_it_be(:member) { create(:user, reporter_of: private_dashboard) }
    let_it_be(:stranger) { create(:user) }
    let_it_be(:admin) { create(:admin) }

    context 'on a private dashboard' do
      it 'is visible to its members only', :aggregate_failures do
        expect(private_event.visible_to_user?(deployer)).to be(true)
        expect(private_event.visible_to_user?(member)).to be(true)
        expect(private_event.visible_to_user?(stranger)).to be(false)
        expect(private_event.visible_to_user?(nil)).to be(false)
      end

      it 'is visible to an administrator in admin mode', :enable_admin_mode do
        expect(private_event.visible_to_user?(admin)).to be(true)
      end

      it 'is not visible to an administrator outside admin mode' do
        expect(private_event.visible_to_user?(admin)).to be(false)
      end
    end

    context 'on a public dashboard' do
      it 'is visible to anyone', :aggregate_failures do
        expect(public_event.visible_to_user?(stranger)).to be(true)
        expect(public_event.visible_to_user?(nil)).to be(true)
      end
    end

    it 'follows the dashboard even when the blueprint is private' do
      private_blueprint = create(:project, :private)
      deployment = OC::Environments::BlueprintDeployment.create!(
        blueprint_project: private_blueprint, deployed_project: public_dashboard, finished_at: Time.current)
      event = EventCreateService.new.oc_deploy_blueprint(deployment, deployer)

      expect(event.visible_to_user?(stranger)).to be(true)
    end
  end

  describe '.contributions' do
    it 'includes deployments' do
      expect(described_class.contributions).to include(private_event, public_event)
    end

    it 'puts the dashboard among the deployer\'s contributed projects' do
      expect(deployer.contributed_projects).to include(private_dashboard, public_dashboard)
    end
  end
end

# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Gitlab::ContributionsCalendar, '(OC blueprint deployments)', feature_category: :user_profile do
  let_it_be(:blueprint) { create(:project, :public) }
  let_it_be(:private_dashboard) { create(:project, :private) }
  let_it_be(:public_dashboard) { create(:project, :public) }
  let_it_be_with_reload(:deployer) { create(:user, developer_of: [private_dashboard, public_dashboard]) }
  let_it_be(:member) { create(:user, reporter_of: private_dashboard) }
  let_it_be(:stranger) { create(:user) }

  def deploy(dashboard)
    deployment = OC::Environments::BlueprintDeployment.create!(
      blueprint_project: blueprint, deployed_project: dashboard, finished_at: Time.current)
    EventCreateService.new.oc_deploy_blueprint(deployment, deployer)
    Event.find_by!(target_type: deployment.class.name, target_id: deployment.id)
  end

  def contributions_seen_by(viewer)
    described_class.new(deployer, viewer).activity_dates.values.sum
  end

  context 'with a deployment from a private dashboard' do
    let_it_be(:event) { deploy(private_dashboard) }

    it 'is counted and listed for someone who can see the dashboard', :aggregate_failures do
      expect(contributions_seen_by(member)).to eq(1)
      expect(described_class.new(deployer, member).events_by_date(event.created_at.to_date))
        .to contain_exactly(event)
    end

    it 'is hidden from someone who cannot', :aggregate_failures do
      expect(contributions_seen_by(stranger)).to eq(0)
      expect(contributions_seen_by(nil)).to eq(0)
    end

    it 'is counted for anyone once the deployer shows private contributions' do
      deployer.update!(include_private_contributions: true)

      expect(contributions_seen_by(stranger)).to eq(1)
    end

    it 'stops counting once the deployment row is gone, as when its blueprint is deleted' do
      OC::Environments::BlueprintDeployment.where(id: event.target_id).delete_all

      expect(contributions_seen_by(member)).to eq(0)
    end
  end

  context 'with a deployment from a public dashboard' do
    before_all do
      deploy(public_dashboard)
    end

    it 'is counted for anyone' do
      expect(contributions_seen_by(nil)).to eq(1)
    end
  end
end

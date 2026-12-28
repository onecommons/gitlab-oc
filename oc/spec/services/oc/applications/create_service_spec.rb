# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Applications::CreateService, feature_category: :system_access do
  let_it_be(:owner) { create(:user) }

  let(:source) { create(:oauth_application, :oc_pairwise, owner: owner) }
  let(:params) do
    attributes_for(:oauth_application, :oc_pairwise)
      .merge(owner: owner, organization_id: owner.organization_id, name: 'Second', oc_pairwise_ids_from: source.id)
  end

  subject(:application) do
    described_class.new(owner, ActionController::TestRequest.create({}), params).execute
  end

  it 'creates an application that shares user IDs' do
    expect(application).to be_persisted
    expect(application.oc_pairwise_application.sector).to eq(source.oc_pairwise_application.sector)
  end

  # Saved without its record, it would get the users' real IDs
  context 'when the application to share with is deleted meanwhile' do
    before do
      source
      allow_next_instance_of(OC::Authn::OauthPairwiseApplication) do |record|
        allow(record).to receive(:count_in_sector).and_wrap_original do |original|
          OC::Authn::OauthPairwiseApplication.where(oauth_application_id: source.id).delete_all
          original.call
        end
      end
    end

    it 'creates nothing', :aggregate_failures do
      expect(application).not_to be_persisted
      expect(application.errors.full_messages).to include(/was not found/)
      expect(Authn::OauthApplication.where(name: 'Second')).to be_empty
    end

    it "creates nothing in a caller's transaction either", :aggregate_failures do
      expect { ApplicationRecord.transaction { application } }
        .to raise_error(OC::Authn::OauthPairwiseApplication::SectorGoneError)
      expect(Authn::OauthApplication.where(name: 'Second')).to be_empty
    end
  end
end

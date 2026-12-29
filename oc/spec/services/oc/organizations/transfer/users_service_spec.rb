# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Organizations::Transfer::UsersService, feature_category: :organization do
  let_it_be(:old_organization, freeze: false) { create(:organization) }
  let_it_be(:new_organization) { create(:organization) }
  let_it_be_with_refind(:user) { create(:user, organization: old_organization) }

  it 'moves the private user IDs along with their application' do
    application = create(:oauth_application, :oc_pairwise, owner: user, organization: old_organization)

    described_class.new(users: User.id_in(user.id), new_organization: new_organization).execute

    expect(application.reload.organization_id).to eq(new_organization.id)
    expect(application.oc_pairwise_application.reload.organization_id).to eq(new_organization.id)
  end

  it 'moves the keys of tokens along with them' do
    token = create(:oauth_access_token, resource_owner: user, organization: old_organization)
    binding = OC::Authn::OauthDpopBinding.bind!(token, 'a' * 43)

    described_class.new(users: User.id_in(user.id), new_organization: new_organization).execute

    expect([token, binding].map { |record| record.reload.organization_id }).to all(eq(new_organization.id))
  end
end

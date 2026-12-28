# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Organizations::Transfer::GroupsService, feature_category: :organization do
  let_it_be(:old_organization, freeze: false) { create(:organization) }
  let_it_be(:new_organization) { create(:organization) }
  let_it_be_with_refind(:user) { create(:user, organization: old_organization) }
  let_it_be_with_refind(:group) { create(:group, organization: old_organization) }

  before_all do
    group.add_owner(user)
    ::Organizations::OrganizationUser.create_owner(new_organization, user)
  end

  it 'moves the private user IDs along with their application' do
    application = create(:oauth_application, :oc_pairwise, owner_id: group.id, owner_type: 'Namespace',
      organization: old_organization)

    result = described_class.new(group: group, new_organization: new_organization, current_user: user).execute
    expect(result).to be_success, result.message

    expect(application.reload.organization_id).to eq(new_organization.id)
    expect(application.oc_pairwise_application.reload.organization_id).to eq(new_organization.id)
  end
end

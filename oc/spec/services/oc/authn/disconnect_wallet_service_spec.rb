# frozen_string_literal: true

require 'spec_helper'

RSpec.describe OC::Authn::DisconnectWalletService, feature_category: :system_access do
  let_it_be(:user) { create(:user) }
  let_it_be(:other) { create(:user) }
  let_it_be(:wallet) do
    create(:oauth_application, owner: nil, scopes: 'cloud.unfurl.credential', confidential: false)
  end

  subject(:execute) { described_class.new(user).execute }

  before do
    stub_application_setting(oc_credentials_application_uid: wallet.uid)
  end

  def token(resource_owner, application = wallet)
    create(:oauth_access_token, resource_owner: resource_owner, application: application)
  end

  it 'ends the enrollment and signs every copy of the wallet out', :aggregate_failures do
    enrollment = create(:oc_credential_enrollment, user: user)
    copies = Array.new(2) { token(user) }
    code = create(:oauth_access_grant, application: wallet, resource_owner_id: user.id)
    kept = [token(other), token(user, create(:oauth_application))]

    expect(execute).to be_success

    expect(enrollment.reload).to be_ending
    expect([*copies, code].map(&:reload)).to all(be_revoked)
    expect(kept.map(&:reload)).to all(satisfy { |any| !any.revoked? })
  end

  it 'ends nothing if the tokens could not be revoked', :aggregate_failures do
    enrollment = create(:oc_credential_enrollment, user: user)
    allow(Authn::OauthApplication).to receive(:revoke_tokens_and_grants_for).and_raise(ActiveRecord::QueryCanceled)

    expect { execute }.to raise_error(ActiveRecord::QueryCanceled)
    expect(enrollment.reload).to be_active
  end

  it 'does nothing without a wallet', :aggregate_failures do
    create(:oc_credential_enrollment, user: other)
    mine = token(user)

    expect(execute).to be_error
    expect(mine.reload).not_to be_revoked
  end
end

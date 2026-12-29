# frozen_string_literal: true

require 'spec_helper'

RSpec.describe OC::Authn::EndSignInsService, feature_category: :system_access do
  let_it_be_with_reload(:user) { create(:user) }
  let_it_be(:other) { create(:user) }
  let_it_be(:application) { create(:oauth_application, scopes: 'openid profile email read_user api') }
  let_it_be(:wallet) do
    create(:oauth_application, owner: nil, scopes: 'cloud.unfurl.credential', confidential: false)
  end

  before do
    stub_application_setting(oc_credentials_application_uid: wallet.uid)
  end

  def token(scopes, owner: user, app: application)
    create(:oauth_access_token, resource_owner: owner, application: app, scopes: scopes)
  end

  def change_password
    password = User.random_password
    user.update!(password: password, password_confirmation: password)
  end

  it 'revokes what only signs the user in', :aggregate_failures do
    sign_ins = ['openid', 'openid profile email', 'read_user', 'openid read_user'].map { |scopes| token(scopes) }
    code = create(:oauth_access_grant, application: application, resource_owner_id: user.id, scopes: 'openid')
    kept = [token('api'), token('openid api'), token('openid', owner: other)]
    change_password

    expect([*sign_ins, code].map(&:reload)).to all(be_revoked)
    expect(kept.map(&:reload)).to all(satisfy { |any| !any.revoked? })
  end

  it 'works for private IDs too' do
    pairwise = create(:oauth_application, :oc_pairwise)
    sign_in = token('openid', app: pairwise)
    change_password

    expect(sign_in.reload).to be_revoked
  end

  it 'disconnects the wallet, which can connect again', :aggregate_failures do
    enrollment = create(:oc_credential_enrollment, user: user, latest_expires: Date.current.end_of_month)
    wallet_token = token('cloud.unfurl.credential', app: wallet)

    expect { change_password }
      .to have_enqueued_mail(Notify, :oc_wallet_disconnected_email).with(enrollment, anything)
    expect(wallet_token.reload).to be_revoked
    expect { expect(OC::Authn::CredentialEnrollment.for(user)).to eq(enrollment) }
      .not_to change { enrollment.reload.attributes }
    expect(OC::Authn::WalletConnection.new(user).replacements_used).to eq(0)
  end

  it 'signs out a wallet that has no credential yet' do
    wallet_token = token('cloud.unfurl.credential', app: wallet)
    change_password

    expect(wallet_token.reload).to be_revoked
  end

  it 'does nothing when something else changes, or the password is only stored anew', :aggregate_failures do
    sign_in = token('openid')
    user.update!(name: 'New name')
    user.update_column(:encrypted_password, User.new(password: user.password).encrypted_password)

    expect(sign_in.reload).not_to be_revoked
  end

  it 'does nothing when the change is rolled back' do
    sign_in = token('openid')
    User.transaction do
      change_password
      raise ActiveRecord::Rollback
    end

    expect(sign_in.reload).not_to be_revoked
  end
end

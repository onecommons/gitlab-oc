# frozen_string_literal: true

require 'spec_helper'

RSpec.describe 'The wallet pages', :clean_gitlab_redis_rate_limiting, feature_category: :system_access do
  let_it_be_with_reload(:user) { create(:user, :with_namespace, created_at: 1.month.ago) }
  let_it_be(:wallet) do
    create(:oauth_application, owner: nil, name: 'Unfurl Wallet', scopes: 'cloud.unfurl.credential',
      confidential: false, redirect_uri: 'http://127.0.0.1/callback')
  end

  let(:enabled) { true }
  let(:replacements) { 2 }

  before do
    stub_application_setting(oc_credentials_enabled: enabled, oc_credentials_application_uid: wallet.uid,
      oc_credentials_service_url: 'http://127.0.0.1:8791', oc_credentials_yearly_replacements: replacements)
    travel_to(Time.utc(2027, 1, 12, 9))
    sign_in(user)
  end

  def enroll(owner = user, **attributes)
    create(:oc_credential_enrollment, user: owner, **attributes)
  end

  def connect(owner = user)
    sign_wallet_in(owner)
    enroll(owner, latest_expires: Date.new(2027, 1, 31), last_renewed_at: Time.current)
  end

  def sign_wallet_in(owner = user)
    create(:oauth_access_token, application: wallet, resource_owner: owner, scopes: wallet.scopes)
  end

  def html
    Nokogiri::HTML(response.body)
  end

  def text(testid)
    html.at_css("[data-testid=#{testid}]")&.text.to_s.squish
  end

  def authorize_params
    { client_id: wallet.uid, redirect_uri: 'http://127.0.0.1:49152/callback', response_type: 'code',
      scope: 'cloud.unfurl.credential', state: 'the-state', code_challenge: 'c' * 43, code_challenge_method: 'S256' }
  end

  def emailed_token
    mail = ActiveJob::Base.queue_adapter.enqueued_jobs.find { |job| job['arguments'][1] == 'oc_wallet_link_email' }
    ActiveJob::Arguments.deserialize(mail['arguments']).last[:args].last
  end

  describe 'the Wallet page' do
    it 'shows no wallet, and starts nothing', :aggregate_failures do
      expect { get oc_user_settings_wallet_path }.not_to change { OC::Authn::CredentialEnrollment.count }

      expect(text('oc-wallet')).to include('Your account has no wallet')
      expect(html.at_css('[data-testid=oc-lost-wallet]')).to be_nil
    end

    it 'shows a connected wallet without its number', :aggregate_failures do
      number = connect.number
      get oc_user_settings_wallet_path

      expect(text('oc-wallet')).to include('January 12, 2027')
      expect(html.at_css('[data-testid=oc-lost-wallet]')).to be_present
      expect(response.body).not_to include(number)
    end

    it 'disconnects the wallet, which can connect again at once', :aggregate_failures do
      enrollment = connect
      get oc_user_settings_wallet_path
      expect(html.at_css('[data-testid=oc-disconnect-wallet]')['data-method']).to eq('delete')

      expect { delete oc_user_settings_wallet_path }
        .to have_enqueued_mail(Notify, :oc_wallet_disconnected_email).with(enrollment, Time.current)
      get oc_user_settings_wallet_path
      expect(html.at_css('[data-testid=oc-wallet]')['data-status']).to eq('disconnected')
      expect(text('oc-wallet-disconnected')).to include('work until January 31, 2027')
      expect(html.at_css('[data-testid=oc-disconnect-wallet]')).to be_nil
      expect(html.at_css('[data-testid=oc-lost-wallet]')).to be_present

      sign_wallet_in
      get oc_user_settings_wallet_path
      expect(html.at_css('[data-testid=oc-wallet]')['data-status']).to eq('connected')
      expect(OC::Authn::CredentialEnrollment.for(user)).to eq(enrollment)
    end

    it 'says that the credentials of a disconnected wallet have expired' do
      enroll(latest_expires: Date.new(2026, 12, 31))
      get oc_user_settings_wallet_path

      expect(text('oc-wallet-disconnected')).to include('credentials have expired')
    end

    it 'disconnects nothing without a wallet' do
      expect { delete oc_user_settings_wallet_path }.not_to have_enqueued_mail
    end

    it 'lets a user end a connection whose first answer got lost', :aggregate_failures do
      enroll
      get oc_user_settings_wallet_path

      expect(text('oc-wallet')).to include('Connection not finished')
      expect(html.at_css('[data-testid=oc-lost-wallet]')).to be_present
    end

    it 'shows the day of the signing service after the end' do
      enroll(state: :ended, latest_expires: Date.new(2027, 1, 31), delete_after: Date.new(2027, 2, 28))
      get oc_user_settings_wallet_path

      expect(text('oc-wallet-wait')).to include('until February 28, 2027', 'from March 1, 2027')
    end

    it 'does not make the user wait if the signing service had nothing' do
      enroll(state: :ended)
      get oc_user_settings_wallet_path

      expect(text('oc-wallet')).to include('Your account has no wallet')
    end

    it 'explains the limit' do
      [300, 200].each { |days| enroll(state: :ended, replacement: true, created_at: days.days.ago) }
      get oc_user_settings_wallet_path

      expect(text('oc-wallet-wait')).to include('2 times in 12 months', 'from March 18, 2027')
    end

    context 'when lost wallets cannot be replaced' do
      let(:replacements) { 0 }

      it 'says so' do
        enroll(state: :ended)
        get oc_user_settings_wallet_path

        expect(text('oc-wallet-wait')).to include("doesn't let users connect a new one")
      end
    end

    it 'is in the menu' do
      get user_settings_active_sessions_path

      expect(response.body).to include(oc_user_settings_wallet_path)
    end

    context 'when credentials are turned off' do
      let(:enabled) { false }

      it 'does not exist', :aggregate_failures do
        get user_settings_active_sessions_path
        expect(response.body).not_to include(oc_user_settings_wallet_path)

        get oc_user_settings_wallet_path
        expect(response).to have_gitlab_http_status(:not_found)
      end

      it 'still lets a user end a wallet', :aggregate_failures do
        enrollment = connect
        get user_settings_active_sessions_path
        expect(response.body).to include(oc_user_settings_wallet_path)

        post oc_user_settings_lost_wallet_path, params: { current_password: user.password }
        expect(enrollment.reload).to be_ending
      end
    end

    it 'needs a signed-in user' do
      sign_out(user)
      get oc_user_settings_wallet_path

      expect(response).to redirect_to(new_user_session_path)
    end
  end

  describe 'a lost wallet of a user with a password' do
    let!(:enrollment) { connect }

    it 'ends with the password', :aggregate_failures do
      get oc_user_settings_lost_wallet_path
      expect(text('oc-next-wallet')).to include('February 1, 2027 at the earliest')
      expect(html.at_css('[data-testid=oc-disconnect-form] .js-password')['data-name']).to eq('current_password')

      post oc_user_settings_lost_wallet_path, params: { current_password: user.password }

      expect(response).to redirect_to(oc_user_settings_wallet_path)
      expect(enrollment.reload).to be_ending

      get oc_user_settings_wallet_path
      expect(text('oc-wallet-wait')).to include('still being disconnected', 'February 1, 2027 at the earliest')
    end

    it 'does not end with a wrong password, or none', :aggregate_failures do
      expect { post oc_user_settings_lost_wallet_path, params: { current_password: 'wrong' } }
        .to change { user.reload.failed_attempts }.by(1)
      post oc_user_settings_lost_wallet_path

      expect(response).to redirect_to(oc_user_settings_lost_wallet_path)
      expect(enrollment.reload).to be_active
    end

    it 'also ends with a link by email', :aggregate_failures do
      expect { post oc_user_settings_lost_wallet_link_path }.to have_enqueued_mail(Notify, :oc_wallet_link_email)
      token = emailed_token

      get oc_user_settings_lost_wallet_path(token: token)
      expect(html.at_css('[name=current_password]')).to be_nil

      post oc_user_settings_lost_wallet_path, params: { token: token }
      expect(enrollment.reload).to be_ending
    end

    it 'does not end with a wrong link, and counts it as no wrong password', :aggregate_failures do
      expect { post oc_user_settings_lost_wallet_path, params: { token: 'wrong' } }
        .not_to change { user.reload.failed_attempts }
      expect(enrollment.reload).to be_active

      get oc_user_settings_lost_wallet_path(token: 'wrong')
      expect(html.at_css('[name=current_password]')).to be_present
    end
  end

  describe 'a lost wallet of a user without a password' do
    let!(:enrollment) { connect }

    before do
      user.update!(password_automatically_set: true)
    end

    it 'ends with a link by email, which only shows the page', :aggregate_failures do
      expect { post oc_user_settings_lost_wallet_link_path }.to have_enqueued_mail(Notify, :oc_wallet_link_email)
      token = emailed_token

      get oc_user_settings_lost_wallet_path(token: token)
      expect(html.at_css('[data-testid=oc-disconnect-form] input[name=token]')['value']).to eq(token)
      expect(enrollment.reload).to be_active

      post oc_user_settings_lost_wallet_path, params: { token: token }
      expect(enrollment.reload).to be_ending
    end

    it 'does not end without a link', :aggregate_failures do
      ['', 'wrong', nil].each { |token| post oc_user_settings_lost_wallet_path, params: { token: token }.compact }

      expect(response).to redirect_to(oc_user_settings_lost_wallet_path)
      expect(enrollment.reload).to be_active
    end

    it 'does not end after 30 minutes' do
      token = enrollment.generate_token_for(:disconnection)
      travel 31.minutes
      post oc_user_settings_lost_wallet_path, params: { token: token }

      expect(enrollment.reload).to be_active
    end

    it 'does not end the next wallet with an old link' do
      token = enrollment.generate_token_for(:disconnection)
      enrollment.update!(state: :ended)
      following = connect
      post oc_user_settings_lost_wallet_path, params: { token: token }

      expect(following.reload).to be_active
    end

    it 'does not work for another account', :aggregate_failures do
      other = create(:user, password_automatically_set: true)
      others = connect(other)
      token = enrollment.generate_token_for(:disconnection)
      sign_in(other)
      get oc_user_settings_lost_wallet_path(token: token)
      expect(html.at_css('[data-testid=oc-disconnect-form]')).to be_nil

      post oc_user_settings_lost_wallet_path, params: { token: token }
      expect([enrollment, others].map(&:reload)).to all(be_active)
    end

    it 'limits the emails' do
      expect { 7.times { post oc_user_settings_lost_wallet_link_path } }
        .to have_enqueued_mail(Notify, :oc_wallet_link_email).exactly(5).times
    end
  end

  describe 'the authorize page' do
    it 'has its own text', :aggregate_failures do
      get oauth_authorization_path(authorize_params)

      expect(text('oc-wallet-consent')).to include('Your account can have one wallet at a time.')
      expect(text('authorization-button')).to eq('Connect wallet')
      expect(html.at_css('[data-testid=oc-wallet-exists]')).to be_nil
    end

    it 'has it for administrators too' do
      sign_in(create(:admin, created_at: 1.month.ago))
      get oauth_authorization_path(authorize_params)

      expect(response.body).not_to include('act as an administrator')
    end

    it 'says that a wallet is connected already' do
      connect
      get oauth_authorization_path(authorize_params)

      expect(text('oc-wallet-exists')).to include('A different wallet will be refused.')
    end

    it 'refuses while the old wallet has valid credentials', :aggregate_failures do
      enroll(state: :ending, latest_expires: Date.new(2027, 1, 31))
      get oauth_authorization_path(authorize_params)
      expect(text('oc-wallet-refused')).to include('February 1, 2027 at the earliest')
      expect(html.at_css('[data-testid=oc-return-link]')['href']).to include('error=access_denied', 'state=the-state')

      expect { post oauth_authorization_path, params: authorize_params }
        .not_to change { OauthAccessGrant.count }
    end

    it 'refuses an administrator who impersonates the user', :enable_admin_mode, :aggregate_failures do
      sign_in(create(:admin))
      post impersonate_admin_user_path(user)
      get oauth_authorization_path(authorize_params)
      expect(text('oc-wallet-refused')).to include("You're impersonating @#{user.username}")

      expect { post oauth_authorization_path, params: authorize_params }
        .not_to change { OauthAccessGrant.count }
    end

    it 'refuses new and unconfirmed accounts', :aggregate_failures do
      sign_in(create(:user))
      get oauth_authorization_path(authorize_params)
      expect(text('oc-wallet-refused')).to include('must be at least 1 day old')

      stub_application_setting_enum('email_confirmation_setting', 'soft')
      sign_in(create(:user, :unconfirmed, created_at: 1.month.ago))
      get oauth_authorization_path(authorize_params)
      expect(html.at_css('[data-testid=oc-resend-link]')).to be_present
    end
  end

  describe 'the authorized applications' do
    before do
      stub_feature_flags(iam_svc_oauth: false)
    end

    it 'explains what revoking does, for the wallet only', :aggregate_failures do
      [wallet, create(:oauth_application)].each do |application|
        create(:oauth_access_token, application: application, resource_owner: user, scopes: application.scopes)
      end
      get user_settings_applications_path

      expect(html.css('[data-testid=oc-wallet-note]').size).to eq(1)
    end

    it 'disconnects the wallet when revoked', :aggregate_failures do
      enrollment = connect
      expect { delete oauth_authorized_application_path(wallet) }
        .to have_enqueued_mail(Notify, :oc_wallet_disconnected_email).with(enrollment, Time.current)

      expect(OauthAccessToken.where(application: wallet, revoked_at: nil)).to be_empty
      expect(enrollment.reload).to be_active
    end

    it 'sends no email for another application' do
      connect
      other = create(:oauth_access_token, resource_owner: user).application

      expect { delete oauth_authorized_application_path(other) }.not_to have_enqueued_mail
    end
  end

  describe 'the emails' do
    let(:bodies) { [mail.html_part, mail.text_part].map { |part| CGI.unescapeHTML(part.body.decoded) } }

    context 'when a wallet is connected' do
      let(:mail) { Notify.oc_wallet_connected_email(connect) }

      it 'tells how to undo it', :aggregate_failures do
        expect(mail.to).to eq([user.notification_email_or_default])
        expect(bodies).to all(include('January 12, 2027 09:00 UTC', oc_user_settings_wallet_url))
      end
    end

    context 'when a wallet signs in again' do
      let(:mail) { Notify.oc_wallet_signed_in_again_email(connect, Time.current) }

      it 'tells how to undo it', :aggregate_failures do
        expect(mail.subject).to include('signed in to your')
        expect(bodies).to all(include('January 12, 2027 09:00 UTC', oc_user_settings_wallet_url))
      end
    end

    context 'when a wallet is disconnected' do
      let(:mail) { Notify.oc_wallet_disconnected_email(connect, Time.current) }

      it 'says what still works', :aggregate_failures do
        expect(mail.subject).to include('was disconnected')
        expect(bodies).to all(include('January 12, 2027 09:00 UTC', 'work until January 31, 2027'))
      end
    end

    context 'when the connection to a lost wallet is ended' do
      let(:mail) do
        Notify.oc_wallet_ended_email(enroll(state: :ending, latest_expires: Date.new(2027, 1, 31)))
      end

      it 'says what still works', :aggregate_failures do
        expect(mail.subject).to include('was ended')
        expect(bodies).to all(include('on February 1, 2027 at the earliest', 'work until January 31, 2027'))
      end
    end

    context 'when the user has a new wallet by the time of the email' do
      let(:mail) do
        old = enroll(state: :ended)
        connect
        Notify.oc_wallet_ended_email(old)
      end

      it 'still warns, without a date for a new one', :aggregate_failures do
        expect(bodies).to all(include('reported as lost'))
        expect(bodies.join).not_to include('at the earliest')
      end
    end

    context 'when a user asks for a link' do
      let(:mail) { Notify.oc_wallet_link_email(user, 'the-token') }

      it 'has the link', :aggregate_failures do
        expect(mail.to).to eq([user.email])
        expect(bodies).to all(include(oc_user_settings_lost_wallet_url(token: 'the-token')))
      end
    end
  end
end

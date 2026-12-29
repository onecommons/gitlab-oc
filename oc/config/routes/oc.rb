# frozen_string_literal: true

# Fork-owned top-level routes. These are drawn before upstream's, so nothing
# here may use a wildcard segment under a namespace upstream owns: it would
# swallow every route a later release adds there.

# OC Change #713 -- a user's dashboard project is reachable by name
resources(:home,
  as: :unfurl_home,
  controller: :unfurl_home,
  param: :username,
  only: [:index, :show])

# OC Change #965 -- the public cloud map
get '/cloud', to: 'public_cloud#index', as: :public_cloud

get '/sitemap', to: 'sitemap#show', format: :xml

# OC Change #172, #1064 -- the dashboard app lived under /dashboard until 2022,
# and these are bookmarks. Each names a second segment upstream does not use.
scope :dashboard do
  # Found, not moved permanently: a browser that cached a 301 here would keep
  # following it if upstream ever claims one of these paths.
  %w[applications deployments environments settings].each do |legacy|
    get legacy, to: redirect('home', status: 302), as: :"oc_legacy_dashboard_#{legacy}"
    get "#{legacy}/*rest", to: redirect('home', status: 302), as: :"oc_legacy_dashboard_#{legacy}_rest"
  end
end

# OC Change #1259 -- the marketing site owns these paths
%w[about blog developer-guide discord faq guide news privacypolicy terms].each do |page|
  name = page.tr('-', '_')

  get page, to: redirect("https://www.unfurl.cloud/#{page}"), as: :"static_#{name}"
  get "#{page}/*rest",
    to: redirect { |params, _request| "https://www.unfurl.cloud/#{page}/#{params[:rest]}" },
    as: :"static_#{name}_rest"
end

# OC Change -- anonymous credentials for wallets
scope module: 'oc/oauth', controller: :credentials do
  get '/.well-known/openid-credential-issuer', action: :metadata, as: :oc_credential_issuer_metadata
  post '/oauth/credential_nonce', action: :nonce, as: :oc_oauth_credential_nonce
  post '/oauth/credential', action: :create, as: :oc_oauth_credential
end

scope '/-/user_settings/wallet', module: 'oc/user_settings', controller: :wallets do
  get '/', action: :show, as: :oc_user_settings_wallet
  delete '/', action: :disconnect, as: nil
  get :lost, action: :lost, as: :oc_user_settings_lost_wallet
  post :lost, action: :end_connection, as: nil
  post 'lost/link', action: :send_link, as: :oc_user_settings_lost_wallet_link
end

# frozen_string_literal: true

# OC Change #965 -- the public cloud map, drawn by the oc-pages public_cloud
# package from the Unfurl server's cloudmap.
class PublicCloudController < ApplicationController
  skip_before_action :authenticate_user!

  feature_category :groups_and_projects

  def index; end
end

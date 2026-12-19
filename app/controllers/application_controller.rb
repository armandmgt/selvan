class ApplicationController < ActionController::Base
  include Authentication
  include JsonApi
  include Pagy::Method

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  # Native clients (`Selvan-iOS/<build>`, `Selvan-Android/<build>`) aren't a guarded browser, so they pass.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes
end

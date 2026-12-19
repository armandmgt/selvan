# frozen_string_literal: true

# Imported activities used to stay on "Unknown"; the ones already stored get
# their town from a job, since a Strava archive can mean thousands of them.
class BackfillActivityLocations < ActiveRecord::Migration[8.1]
  def up
    BackfillActivityLocationsJob.perform_later
  end

  def down; end
end

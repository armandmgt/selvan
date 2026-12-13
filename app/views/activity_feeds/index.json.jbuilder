json.periods @periods do |period|
  json.extract! period, :key, :distance, :moving_time, :elevation_gain, :count, :buckets, :delta_pct, :active_count
end

json.awaiting_name @awaiting_name do |activity|
  json.id activity.id
  json.sport activity.sport
  json.start_time activity.start_time.utc.iso8601
  json.distance activity.distance&.to_f
end

json.overdue_components @overdue_components do |component|
  json.id component.id
  json.kind component.kind
  json.nickname component.nickname
  json.gear_id component.gear_id
  json.gear_name component.gear.name
  json.progress component.progress
  json.service_interval_km component.service_interval_km
end

json.records do
  { cycling: @cycling_records, running: @running_records }.each do |category, records|
    if records
      json.set! category do
        json.longest_distance records[:longest_distance]&.then { { activity_id: it.id, activity_name: it.name, value: it.distance.to_f } }
        json.most_elevation records[:most_elevation]&.then { { activity_id: it.id, activity_name: it.name, value: it.total_elevation_gain.to_f } }
        json.fastest_speed records[:fastest_speed]&.then { { activity_id: it.id, activity_name: it.name, value: it.max_speed.to_f } }
      end
    else
      json.set! category, nil
    end
  end
end

json.recent @recent_activities do |activity|
  json.partial! "activities/activity_summary", activity: activity
end

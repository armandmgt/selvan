# What a list row shows. Shared by the list, the dashboard and the detail.
# SI units only (docs/native-json-api.md).
json.id activity.id
json.name activity.name
json.sport activity.sport
json.start_time activity.start_time.utc.iso8601
json.location activity.location
json.distance activity.distance&.to_f
json.moving_time activity.active_time_duration.to_i
json.total_elevation_gain activity.total_elevation_gain&.to_f

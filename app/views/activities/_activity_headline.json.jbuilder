# The detail screen's headline numbers: the list summary plus the full metrics (SI units).
moving_seconds = activity.moving_seconds

json.id activity.id
json.name activity.name
json.sport activity.sport
json.sport_category activity.sport_category
json.start_time activity.start_time.utc.iso8601
json.end_time activity.end_time.utc.iso8601
json.location activity.location
json.distance activity.distance&.to_f
json.moving_time moving_seconds
json.elapsed_time (activity.end_time - activity.start_time).to_i
json.total_elevation_gain activity.total_elevation_gain&.to_f
json.avg_speed(activity.distance&.positive? && moving_seconds.positive? ? (activity.distance / moving_seconds).to_f.round(3) : nil)
json.max_speed activity.max_speed&.to_f
json.avg_heart_rate activity.avg_heart_rate
json.max_heart_rate activity.max_heart_rate
json.avg_power activity.avg_power
json.normalized_power activity.normalized_power&.round
json.max_power activity.max_power
json.avg_cadence activity.avg_cadence

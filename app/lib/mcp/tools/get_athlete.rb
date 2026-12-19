module Mcp
  module Tools
    class GetAthlete < Mcp::Tool
      tool_name "get_athlete"
      title "Athlete profile"
      description <<~TEXT.squish
        The rider's training thresholds: FTP, the FTP Selvan suggests from their best 20-minute power
        of the last six months, max heart rate, and the heart-rate and power zones these give.
        A zone's max is exclusive and null for the top zone. Null wherever the rider set nothing.
      TEXT
      annotations read_only_hint: true, idempotent_hint: true, open_world_hint: false

      output_schema(
        type: "object",
        properties: {
          ftp_w: nullable(type: "integer"),
          suggested_ftp_w: nullable(type: "integer"),
          best_20_min_power_w: nullable(type: "number"),
          max_heart_rate_bpm: nullable(type: "integer"),
          heart_rate_zones: nullable(type: "array", items: {
            type: "object",
            properties: { zone: { type: "integer" }, min_bpm: { type: "number" }, max_bpm: nullable(type: "number") },
            required: %w[zone min_bpm max_bpm], additionalProperties: false
          }),
          power_zones: nullable(type: "array", items: {
            type: "object",
            properties: { zone: { type: "integer" }, min_w: { type: "number" }, max_w: nullable(type: "number") },
            required: %w[zone min_w max_w], additionalProperties: false
          }),
          time_zone: { type: "string" }
        },
        required: %w[ftp_w suggested_ftp_w best_20_min_power_w max_heart_rate_bpm heart_rate_zones power_zones time_zone],
        additionalProperties: false
      )

      def self.call(server_context:)
        user = Current.user
        best_20_min_power = user.best_recent_20_minute_power

        result(
          ftp_w: user.ftp,
          suggested_ftp_w: user.suggested_ftp,
          best_20_min_power_w: best_20_min_power && whole(best_20_min_power),
          max_heart_rate_bpm: user.max_heart_rate,
          heart_rate_zones: user.max_heart_rate && zones(ActivityHeartRateZones::HR_ZONES, user.max_heart_rate, unit: "bpm"),
          power_zones: user.ftp && zones(ActivityPower::POWER_ZONES, user.ftp, unit: "w"),
          time_zone: TIME_ZONE
        )
      end

      def self.zones(definitions, threshold, unit:)
        uppers = definitions.map { |zone| zone[:upper_ratio] && whole(zone[:upper_ratio] * threshold) }
        uppers.each_with_index.map do |upper, index|
          { zone: index + 1, "min_#{unit}": index.zero? ? 0 : uppers[index - 1], "max_#{unit}": upper }
        end
      end

      # 0.9 × 190 is 171.00000000000003 in floating point.
      def self.whole(value)
        rounded = value.round(1)
        rounded == rounded.to_i ? rounded.to_i : rounded
      end

      private_class_method :zones, :whole
    end
  end
end

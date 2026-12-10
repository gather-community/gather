# frozen_string_literal: true

# Checks system status for use in the ping page.
class SystemStatus
  BACKUP_TIMES_FILE = "/var/log/latest-backup-times"
  SERVICES = %i[app database redis elasticsearch backups mail].freeze

  # How old the most recently received test mail can be before mail is reported down (and we
  # get paged). Normal operation keeps it around 10 minutes. Four hours rides out delays at our
  # mail relays, which have held mail for up to three hours and then delivered all of it.
  MAIL_MAX_AGE = 4.hours

  # Mail is never reported down overnight, so nobody gets paged in the middle of the night.
  # A problem that is still there in the morning is reported when quiet hours end.
  MAIL_QUIET_HOURS_ZONE = "America/New_York" # rubocop:disable Gather/HardCodedString -- tz identifier
  MAIL_QUIET_HOURS_START = 22 # 10pm
  MAIL_QUIET_HOURS_END = 8 # 8am

  def ok?
    statuses.values.all?
  end

  def statuses
    @statuses ||= SERVICES.map { |s| [s, send("#{s}_up?")] }.to_h
  end

  def app_up?
    true
  end

  def database_up?
    return @database_up if defined?(@database_up)
    @database_up =
      begin
        Cluster.count && true
      rescue ActiveRecord::StatementInvalid
        Rails.logger.debug("[system status] Database down")
        false
      end
  end

  def elasticsearch_up?
    return @elasticsearch_up if defined?(@elasticsearch_up)
    @elasticsearch_up =
      begin
        Work::Shift.search("foo").results.size && true
      rescue Faraday::ConnectionFailed
        Rails.logger.debug("[system status] Elasticsearch down (connection failed error)")
        false
      end
  end

  def redis_up?
    return true if Rails.env.test? # Redis doesn't run in test env.
    return @redis_up if defined?(@redis_up)
    @redis_up =
      begin
        Rails.cache.redis.with { |conn| conn.ping }
        true
      rescue Redis::CannotConnectError
        Rails.logger.debug("[system status] Redis down (cannot connect error)")
        false
      rescue => e
        Rails.logger.debug("[system status] Redis down (#{e.class}: #{e.message})")
        false
      end
  end

  def backups_up?
    return true if Rails.env.test? # We don't want to make real s3cmd calls in tests.
    return @backups_up if defined?(@backups_up)

    latest = `s3cmd ls s3://gather-db-backups`.split("\n").map { |l| l.split("/")[-1][0...-5] }.max

    # The timestamp fetch operation runs an hour after the backup operation so we
    # do 26 hours instead of 24 to allow a little leeway.
    if (@backups_up = Time.current - Time.zone.parse("#{latest} UTC") <= 26.hours)
      true
    else
      Rails.logger.debug("[system status] Backups down (latest timestamp: #{latest}, zone: #{Time.zone})")
      false
    end
  end

  def mail_up?
    latest_received_mail_sent_at = MailTestRun.first&.mail_sent_at
    if latest_received_mail_sent_at
      ago = Time.current - latest_received_mail_sent_at
      Rails.logger.info("MAIL-UPTIME-LINE Last mail received at #{latest_received_mail_sent_at.to_fs}, #{ago} s ago")

      # If mail is sent at t, the next job picks it up at t + 5 mins and sends a new mail
      # So if things are working normally, the max age should be 10 mins give or take
      # We wait well beyond that before raising the alarm (see MAIL_MAX_AGE), and never raise it
      # during quiet hours.
      ago < MAIL_MAX_AGE || mail_quiet_hours?
    else
      Rails.logger.info("MAIL-UPTIME-LINE No mail recieved")
      false
    end
  end

  private

  def mail_quiet_hours?
    hour = Time.current.in_time_zone(MAIL_QUIET_HOURS_ZONE).hour
    hour >= MAIL_QUIET_HOURS_START || hour < MAIL_QUIET_HOURS_END
  end
end

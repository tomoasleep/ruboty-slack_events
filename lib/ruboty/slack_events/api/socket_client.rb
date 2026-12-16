# frozen_string_literal: true

require "async"
require "async/http/endpoint"
require "async/websocket/client"

require "slack-ruby-client"
require "json"

module Ruboty
  module SlackEvents
    module Api
      class SocketClient
        MAX_RECONNECT_INTERVAL = 30 # seconds

        attr_reader :slack_client #: Slack::Web::Client

        # @rbs slack_client: Slack::Web::Client
        def initialize(slack_client:, auto_reconnect: false)
          @slack_client = slack_client
          @auto_reconnect = auto_reconnect
        end

        def connect(&callback) #: Async::Task
          # Open the first URL outside of the task so that misconfiguration raises to the caller.
          url = open_connection_url

          Async do
            if @auto_reconnect
              keep_connected(url, &callback)
            else
              listen(url, &callback)
            end
          end
        end

        private

        def open_connection_url #: String
          res = slack_client.apps_connections_open #: Slack::Messages::Message
          raise res.error unless res.ok

          res.url
        end

        # Slack refreshes Socket Mode connections once every few hours, so the client needs to
        # get a new URL and connect again whenever the connection ends.
        # Ref: https://docs.slack.dev/apis/events-api/using-socket-mode/
        # @rbs url: String?
        def keep_connected(url, &callback) #: void
          failures = 0

          loop do
            retry_after = 0

            begin
              url ||= open_connection_url
              refresh_requested = listen(url) do |message|
                failures = 0 if message.type == "hello"
                callback&.call(message)
              end
              next if refresh_requested

              SlackEvents::Logger.warn("Socket Mode connection closed")
            rescue ::Slack::Web::Api::Errors::TooManyRequestsError => e
              retry_after = e.retry_after
              SlackEvents::Logger.warn("Socket Mode connection rate limited") { e.message }
            rescue ::Slack::Web::Api::Errors::SlackError
              # Not recoverable by retrying. (e.g. invalid token, Socket Mode is turned off)
              raise
            rescue StandardError => e
              SlackEvents::Logger.warn("Socket Mode connection lost") { "#{e.class}: #{e.message}" }
            ensure
              url = nil # The URL is valid only for one connection.
            end

            failures += 1
            backoff = [2**(failures - 1), MAX_RECONNECT_INTERVAL].min
            sleep([backoff, retry_after].max)
          end
        end

        # Read messages until the connection ends.
        # @rbs url: String
        def listen(url, &callback) #: bool -- true if Slack requested to refresh the connection
          # Slack may negotiate HTTP/2 via ALPN, but closes the stream on the WebSocket
          # extended CONNECT request (RFC 8441). Pin HTTP/1.1 to use the classic Upgrade handshake.
          endpoint = Async::HTTP::Endpoint.parse(url, protocol: Async::HTTP::Protocol::HTTP11)
          refresh_requested = false

          Async::WebSocket::Client.connect(endpoint) do |connection|
            while (payload = connection.read) #: Protocol::WebSocket::TextMessage
              response = payload.to_h
              message = Slack::Messages::Message.new(response)

              if message.envelope_id
                # https://api.slack.com/apis/socket-mode#acknowledge
                ack_message = Protocol::WebSocket::TextMessage.generate({ envelope_id: message.envelope_id })
                ack_message.send(connection)
                connection.flush
              end

              begin
                callback&.call(message)
              rescue StandardError => e
                SlackEvents::Logger.error("UnhandledError on socket API callback") { e.full_message }
              end

              # Slack closes the connection a few seconds after this message, so leave it without waiting.
              if @auto_reconnect && message.type == "disconnect" && message.reason == "refresh_requested"
                refresh_requested = true
                break
              end
            end
          end

          refresh_requested
        end
      end
    end
  end
end

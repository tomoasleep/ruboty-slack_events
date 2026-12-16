# frozen_string_literal: true

require "socket"
require "digest/sha1"
require "ruboty/slack_events/api/socket_client"

RSpec.describe Ruboty::SlackEvents::Api::SocketClient do
  # Minimal WebSocket server on a raw socket, to close connections without a close frame as Slack does.
  # Each script is a list of messages for one connection. `:close_frame` sends a normal close frame.
  def start_server(scripts)
    server = TCPServer.new("127.0.0.1", 0)
    thread = Thread.new do
      scripts.each do |script|
        socket = server.accept
        handshake(socket)
        script.each { |item| socket.write(item == :close_frame ? [0x88, 2, 1000].pack("CCn") : text_frame(item)) }
        socket.close_write
        socket.read # Wait until the client leaves.
        socket.close
      end
    end
    [server, thread]
  end

  def handshake(socket)
    key = nil
    while (line = socket.gets) && line != "\r\n"
      key = line.split(": ", 2).last.strip if line.downcase.start_with?("sec-websocket-key:")
    end
    accept = [Digest::SHA1.digest("#{key}258EAFA5-E914-47DA-95CA-C5AB0DC85B11")].pack("m0")
    socket.write("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" \
                 "Sec-WebSocket-Accept: #{accept}\r\n\r\n")
  end

  def text_frame(message)
    body = JSON.generate(message)
    [0x81, body.bytesize].pack("CC") + body
  end

  def hello(number)
    { type: "hello", num_connections: number }
  end

  def api_response(url)
    Slack::Messages::Message.new(ok: true, url: url)
  end

  let(:refresh) { { type: "disconnect", reason: "refresh_requested" } }
  let(:slack_client) { instance_double(Slack::Web::Client) }
  let(:client) { described_class.new(slack_client: slack_client, auto_reconnect: auto_reconnect) }
  let(:auto_reconnect) { true }
  let(:received) { [] }
  let(:sleeps) { [] }

  before do
    allow(Ruboty::SlackEvents::Logger).to receive(:warn)
    allow(client).to receive(:sleep) { |seconds| sleeps << seconds }
  end

  # Runs until apps.connections.open runs out of URLs and returns a fatal error.
  # `errors` are raised between the first and the second connection.
  def run_with(*scripts, errors: [])
    server, thread = start_server(scripts)
    url = "ws://127.0.0.1:#{server.addr[1]}/"
    responses = scripts.map { api_response(url) }.insert(1, *errors)
    allow(slack_client).to receive(:apps_connections_open) do
      response = responses.shift || Slack::Web::Api::Errors::SlackError.new("invalid_auth")
      response.is_a?(Exception) ? raise(response) : response
    end
    Sync { client.connect { |message| received << message.to_h.transform_keys(&:to_sym) }.wait }
  ensure
    thread&.kill
    server&.close
  end

  it "reconnects with new URL without waiting when Slack requests to refresh" do
    expect { run_with([hello(1), refresh], [hello(2), refresh], [hello(3), refresh]) }
      .to raise_error(Slack::Web::Api::Errors::SlackError, "invalid_auth")

    expect(received.filter_map { |m| m[:num_connections] }).to eq [1, 2, 3]
    expect(slack_client).to have_received(:apps_connections_open).exactly(4).times
    expect(sleeps).to be_empty
  end

  it "reconnects when the connection is closed without a close frame" do
    expect { run_with([hello(1)], [hello(2)]) }.to raise_error(Slack::Web::Api::Errors::SlackError)

    expect(received.map { |m| m[:num_connections] }).to eq [1, 2]
    expect(sleeps).to eq [1, 1]
  end

  it "reconnects when the connection is closed with a close frame" do
    expect { run_with([hello(1), :close_frame], [hello(2), :close_frame]) }
      .to raise_error(Slack::Web::Api::Errors::SlackError)

    expect(received.map { |m| m[:num_connections] }).to eq [1, 2]
  end

  it "keeps the connection on warning" do
    expect { run_with([{ type: "disconnect", reason: "warning" }, hello(1)]) }
      .to raise_error(Slack::Web::Api::Errors::SlackError)

    expect(received.last).to include(type: "hello")
  end

  it "backs off until hello is received" do
    expect { run_with([], [], [], [hello(1)]) }.to raise_error(Slack::Web::Api::Errors::SlackError)

    expect(sleeps).to eq [1, 2, 4, 1]
  end

  context "when the API is temporarily unavailable on reconnecting" do
    it "retries and follows Retry-After" do
      rate_limited = Struct.new(:headers).new({ "retry-after" => "40" })
      errors = [
        Slack::Web::Api::Errors::UnavailableError.new(nil),
        Slack::Web::Api::Errors::TooManyRequestsError.new(rate_limited)
      ]

      expect { run_with([hello(1), refresh], [hello(2), refresh], errors: errors) }
        .to raise_error(Slack::Web::Api::Errors::SlackError, "invalid_auth")

      expect(received.filter_map { |m| m[:num_connections] }).to eq [1, 2]
      expect(sleeps).to eq [1, 40]
    end
  end

  context "when auto_reconnect is disabled" do
    let(:auto_reconnect) { false }

    it "ends with EOFError as before" do
      expect { run_with([hello(1), refresh]) }.to raise_error(EOFError, "Could not read frame header!")

      expect(slack_client).to have_received(:apps_connections_open).once
    end
  end
end

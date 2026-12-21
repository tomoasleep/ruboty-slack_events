# frozen_string_literal: true

require "spec_helper"

RSpec.describe Ruboty::Adapters::SlackEvents do
  describe "#say" do
    around do |example|
      original_debug = ENV.fetch("DEBUG", nil)
      ENV["DEBUG"] = "1"
      Ruboty::SlackEvents::Logger.instance_variable_set(:@instance, nil)
      example.run
    ensure
      if original_debug.nil?
        ENV.delete("DEBUG")
      else
        ENV["DEBUG"] = original_debug
      end
      Ruboty::SlackEvents::Logger.instance_variable_set(:@instance, nil)
    end

    let(:slack_client) { instance_double(Slack::Web::Client) }
    let(:adapter) { described_class.allocate }

    before do
      allow(adapter).to receive(:slack_client).and_return(slack_client)
      allow(adapter).to receive(:slackify).and_return(->(text) { text })
      allow(slack_client).to receive(:chat_postMessage)
    end

    it "logs replies without serializing the original cyclic payload" do
      message = { body: "pong", to: "C1" }
      message[:original] = { robot: message }

      expect { adapter.say(message) }.not_to raise_error
    end
  end
end

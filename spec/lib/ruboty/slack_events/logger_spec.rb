# frozen_string_literal: true

require "spec_helper"

RSpec.describe Ruboty::SlackEvents::Logger do
  around do |example|
    original_debug = ENV.fetch("DEBUG", nil)
    described_class.instance_variable_set(:@instance, nil)
    example.run
  ensure
    if original_debug.nil?
      ENV.delete("DEBUG")
    else
      ENV["DEBUG"] = original_debug
    end
    described_class.instance_variable_set(:@instance, nil)
  end

  it "applies the WARN level by default" do
    ENV.delete("DEBUG")

    expect(described_class.log_level).to eq(::Logger::Severity::WARN)
    expect(described_class.instance.level).to eq(::Logger::Severity::WARN)
    expect(described_class.debug?).to be(false)
  end

  it "applies DEBUG=1 to the logger level" do
    ENV["DEBUG"] = "1"

    expect(described_class.instance.level).to eq(::Logger::Severity::DEBUG)
    expect(described_class.debug?).to be(true)
  end
end

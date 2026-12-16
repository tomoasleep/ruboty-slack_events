## Unreleased

- Reconnect Socket Mode connection when `SLACK_AUTO_RECONNECT` is set. The option was documented but had no effect

## 0.3.3 - 2026-07-06

- Fix NoMethodError in user_info_by_name when cache holds nil entry (https://github.com/tomoasleep/ruboty-slack_events/pull/6)
- Fix redundant regexp escape in rubotify filter (https://github.com/tomoasleep/ruboty-slack_events/pull/7)

## 0.3.2 - 2025-09-16

- Ensure that message body is string on SlackEvents#say (https://github.com/tomoasleep/ruboty-slack_events/pull/4)

## 0.3.1 - 2025-04-07

- Let UserResolver#user_info_by_id return nil on user_not_found error (https://github.com/tomoasleep/ruboty-slack_events/pull/2)

## 0.3.0 - 2025-04-04

- Rewrite text filter to parse links and unescape HTML entities

## 0.2.0 - 2025-04-03

- Support reply on threads
- Ignore message events without text field

## 0.1.1 - 2025-04-02

- Add ./bin/run-ruboty script to run ruboty locally with this gem
- Fix message formatting issue when :code option is given

## 0.1.0 - 2025-04-01

- Initial release

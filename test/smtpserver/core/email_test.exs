defmodule Smtpserver.Core.EmailTest do
  use ExUnit.Case
  alias Smtpserver.Core.Email
  alias Smtpserver.Core.SmtpSession

  describe "new/3" do
    test "creates email with basic fields" do
      email = Email.new("sender@example.com", ["recipient@example.com"], "Hello World")

      assert email.from == "sender@example.com"
      assert email.to == ["recipient@example.com"]
      assert email.data == "Hello World"
      assert email.id != nil
      assert email.id != ""
      assert %DateTime{} = email.received_at
    end

    test "creates email with multiple recipients" do
      recipients = ["user1@example.com", "user2@example.com"]
      email = Email.new("sender@example.com", recipients, "Hello All")

      assert email.to == recipients
    end

    test "generates unique IDs for different emails" do
      email1 = Email.new("sender@example.com", ["recipient@example.com"], "Email 1")
      email2 = Email.new("sender@example.com", ["recipient@example.com"], "Email 2")

      assert email1.id != email2.id
    end

    test "sets received_at to current time" do
      before = DateTime.utc_now()
      email = Email.new("sender@example.com", ["recipient@example.com"], "Test")
      after_time = DateTime.utc_now()

      assert DateTime.compare(email.received_at, before) in [:gt, :eq]
      assert DateTime.compare(email.received_at, after_time) in [:lt, :eq]
    end
  end

  describe "from_session/2" do
    test "creates email from completed SMTP session" do
      session = %{
        state: :data,
        client_domain: "client.example.com",
        mail_from: "sender@example.com",
        rcpt_to: ["recipient1@example.com", "recipient2@example.com"],
        data: nil
      }

      email_data = "Subject: Test\r\n\r\nHello World"
      email = Email.from_session(session, email_data)

      assert email.from == "sender@example.com"
      assert email.to == ["recipient1@example.com", "recipient2@example.com"]
      assert email.data == email_data
      assert email.id != nil
      assert %DateTime{} = email.received_at
    end

    test "handles session with single recipient" do
      session = %{
        state: :data,
        client_domain: "client.example.com",
        mail_from: "sender@example.com",
        rcpt_to: ["single@example.com"],
        data: nil
      }

      email = Email.from_session(session, "Test message")
      assert email.to == ["single@example.com"]
    end
  end

  describe "valid?/1" do
    test "returns true for valid email" do
      email = Email.new("sender@example.com", ["recipient@example.com"], "Hello")
      assert Email.valid?(email) == true
    end

    test "returns true for multiple recipients" do
      email =
        Email.new(
          "sender@example.com",
          ["recipient1@example.com", "recipient2@example.com"],
          "Hello"
        )

      assert Email.valid?(email) == true
    end

    test "returns false for email without from" do
      email = %Email{
        id: "test123",
        from: nil,
        to: ["recipient@example.com"],
        data: "Hello",
        received_at: DateTime.utc_now()
      }

      assert Email.valid?(email) == false
    end

    test "returns false for email without to" do
      email = %Email{
        id: "test123",
        from: "sender@example.com",
        to: [],
        data: "Hello",
        received_at: DateTime.utc_now()
      }

      assert Email.valid?(email) == false
    end

    test "returns false for email without data" do
      email = %Email{
        id: "test123",
        from: "sender@example.com",
        to: ["recipient@example.com"],
        data: nil,
        received_at: DateTime.utc_now()
      }

      assert Email.valid?(email) == false
    end

    test "returns false for email with empty data" do
      email = %Email{
        id: "test123",
        from: "sender@example.com",
        to: ["recipient@example.com"],
        data: "",
        received_at: DateTime.utc_now()
      }

      assert Email.valid?(email) == false
    end

    test "returns false for email without id" do
      email = %Email{
        id: nil,
        from: "sender@example.com",
        to: ["recipient@example.com"],
        data: "Hello",
        received_at: DateTime.utc_now()
      }

      assert Email.valid?(email) == false
    end
  end
end

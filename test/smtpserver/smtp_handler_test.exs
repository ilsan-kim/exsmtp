defmodule Smtpserver.SmtpHandlerTest do
  use ExUnit.Case
  alias Smtpserver.SmtpHandler
  alias Smtpserver.Core.SmtpSession

  describe "new/0" do
    test "creates new handler with initial session" do
      handler = SmtpHandler.new()

      assert handler.session.state == :connected
      assert handler.data_buffer == ""
    end
  end

  describe "greeting/0" do
    test "returns SMTP greeting response" do
      {code, message} = SmtpHandler.greeting()

      assert code == 220
      assert is_binary(message)
      assert String.contains?(message, "ready") or String.contains?(message, "SMTP")
    end
  end

  describe "format_response/1" do
    test "formats single line response" do
      response = SmtpHandler.format_response({250, "OK"})

      assert response == "250 OK\r\n"
    end

    test "formats multi-line response" do
      lines = [
        "Hello client.example.com",
        "SIZE 52428800",
        "8BITMIME",
        "HELP"
      ]

      response = SmtpHandler.format_response({250, lines})

      expected =
        "250-Hello client.example.com\r\n" <>
          "250-SIZE 52428800\r\n" <>
          "250-8BITMIME\r\n" <>
          "250 HELP\r\n"

      assert response == expected
    end

    test "formats multi-line response with single item" do
      response = SmtpHandler.format_response({220, ["Service ready"]})

      assert response == "220 Service ready\r\n"
    end

    test "formats empty multi-line response" do
      response = SmtpHandler.format_response({250, []})

      assert response == "250 \r\n"
    end
  end

  describe "handle_line/2 - HELO command" do
    test "handles HELO command successfully" do
      handler = SmtpHandler.new()
      {new_handler, {code, message}} = SmtpHandler.handle_line(handler, "HELO client.example.com")

      assert code == 250
      assert String.contains?(message, "Hello") or String.contains?(message, "OK")
      assert new_handler.session.state == :greeted
      assert new_handler.session.client_domain == "client.example.com"
    end

    test "handles EHLO command successfully" do
      handler = SmtpHandler.new()

      {new_handler, {code, message}} = SmtpHandler.handle_line(handler, "EHLO client.example.com")

      assert code == 250
      assert new_handler.session.state == :greeted
      assert new_handler.session.client_domain == "client.example.com"

      # EHLO should return multi-line response
      assert is_list(message)
      assert length(message) > 1
      assert List.first(message) |> String.contains?("client.example.com")
    end

    test "rejects HELO from wrong state" do
      handler = %{SmtpHandler.new() | session: %{SmtpSession.new() | state: :greeted}}

      {_new_handler, {code, _message}} =
        SmtpHandler.handle_line(handler, "HELO client.example.com")

      # Error response
      assert code >= 500
    end
  end

  describe "handle_line/2 - MAIL FROM command" do
    setup do
      handler = %{
        SmtpHandler.new()
        | session: %{SmtpSession.new() | state: :greeted, client_domain: "client.com"}
      }

      {:ok, handler: handler}
    end

    test "handles MAIL FROM command successfully", %{handler: handler} do
      {new_handler, {code, _message}} =
        SmtpHandler.handle_line(handler, "MAIL FROM:<sender@example.com>")

      assert code == 250
      assert new_handler.session.state == :mail_from
      assert new_handler.session.mail_from == "sender@example.com"
    end

    test "rejects MAIL FROM from wrong state" do
      # connected state
      handler = SmtpHandler.new()

      {_new_handler, {code, _message}} =
        SmtpHandler.handle_line(handler, "MAIL FROM:<sender@example.com>")

      assert code >= 500
    end

    test "rejects invalid email format", %{handler: handler} do
      {_new_handler, {code, _message}} =
        SmtpHandler.handle_line(handler, "MAIL FROM:<invalid-email>")

      assert code >= 500
    end
  end

  describe "handle_line/2 - RCPT TO command" do
    setup do
      session = %{SmtpSession.new() | state: :mail_from, mail_from: "sender@example.com"}
      handler = %{SmtpHandler.new() | session: session}
      {:ok, handler: handler}
    end

    test "handles RCPT TO command successfully", %{handler: handler} do
      {new_handler, {code, _message}} =
        SmtpHandler.handle_line(handler, "RCPT TO:<recipient@example.com>")

      assert code == 250
      assert new_handler.session.state == :rcpt_to
      assert "recipient@example.com" in new_handler.session.rcpt_to
    end

    test "handles multiple RCPT TO commands", %{handler: handler} do
      {handler1, {code1, _}} = SmtpHandler.handle_line(handler, "RCPT TO:<user1@example.com>")
      {handler2, {code2, _}} = SmtpHandler.handle_line(handler1, "RCPT TO:<user2@example.com>")

      assert code1 == 250
      assert code2 == 250
      assert length(handler2.session.rcpt_to) == 2
      assert "user1@example.com" in handler2.session.rcpt_to
      assert "user2@example.com" in handler2.session.rcpt_to
    end

    test "rejects RCPT TO from wrong state" do
      # connected state
      handler = SmtpHandler.new()

      {_new_handler, {code, _message}} =
        SmtpHandler.handle_line(handler, "RCPT TO:<recipient@example.com>")

      assert code >= 500
    end
  end

  describe "handle_line/2 - DATA command" do
    setup do
      session = %{
        SmtpSession.new()
        | state: :rcpt_to,
          mail_from: "sender@example.com",
          rcpt_to: ["recipient@example.com"]
      }

      handler = %{SmtpHandler.new() | session: session}
      {:ok, handler: handler}
    end

    test "handles DATA command successfully", %{handler: handler} do
      {new_handler, {code, message}} = SmtpHandler.handle_line(handler, "DATA")

      # Start mail input
      assert code == 354
      assert String.contains?(message, "End data") or String.contains?(message, ".")
      assert new_handler.session.state == :data
    end

    test "rejects DATA without recipients" do
      session = %{
        SmtpSession.new()
        | state: :mail_from,
          mail_from: "sender@example.com",
          rcpt_to: []
      }

      handler = %{SmtpHandler.new() | session: session}

      {_new_handler, {code, _message}} = SmtpHandler.handle_line(handler, "DATA")

      assert code >= 500
    end
  end

  describe "handle_line/2 - QUIT command" do
    test "handles QUIT command from any state" do
      states = [:connected, :greeted, :mail_from, :rcpt_to, :data]

      for state <- states do
        session = %{SmtpSession.new() | state: state}
        handler = %{SmtpHandler.new() | session: session}

        {new_handler, {code, _message}} = SmtpHandler.handle_line(handler, "QUIT")

        # Service closing
        assert code == 221
        assert new_handler.session.state == :finished
      end
    end
  end

  describe "handle_line/2 - unknown commands" do
    test "handles unknown commands" do
      handler = SmtpHandler.new()

      {_new_handler, {code, _message}} = SmtpHandler.handle_line(handler, "INVALID COMMAND")

      # Command not recognized
      assert code >= 500
    end
  end

  describe "handle_data_line/2" do
    setup do
      path = Application.get_env(:smtpserver, :email_storage_path)
      File.rm_rf(path)

      session = %{
        SmtpSession.new()
        | state: :data,
          mail_from: "sender@example.com",
          rcpt_to: ["recipient@example.com"]
      }

      handler = %{SmtpHandler.new() | session: session}
      {:ok, handler: handler}
    end

    test "collects email data lines", %{handler: handler} do
      {handler1, response1} = SmtpHandler.handle_data_line(handler, "Subject: Test Email")
      {handler2, response2} = SmtpHandler.handle_data_line(handler1, "")
      {handler3, response3} = SmtpHandler.handle_data_line(handler2, "Hello World!")

      # Should not send responses during data collection
      assert response1 == nil
      assert response2 == nil
      assert response3 == nil

      # Should accumulate data
      assert String.contains?(handler3.data_buffer, "Subject: Test Email")
      assert String.contains?(handler3.data_buffer, "Hello World!")
    end

    test "handles end of data marker", %{handler: handler} do
      handler = %{handler | data_buffer: "Subject: Test\r\n\r\nHello World!"}

      {new_handler, {code, _message}} = SmtpHandler.handle_data_line(handler, ".")

      # Message accepted
      assert code == 250
      # Reset for next email
      assert new_handler.session.state == :greeted
      # Buffer cleared
      assert new_handler.data_buffer == ""
    end

    test "handles dot stuffing (lines starting with dot)", %{handler: handler} do
      {new_handler, response} =
        SmtpHandler.handle_data_line(handler, "..This line started with a dot")

      assert response == nil
      assert String.contains?(new_handler.data_buffer, ".This line started with a dot")
    end

    test "saves email when data is complete", %{handler: handler} do
      # Setup handler with some data
      handler = %{handler | data_buffer: "Subject: Test\r\n\r\nHello World!"}

      # Mock EmailStorage to verify save was called
      {_new_handler, {code, _message}} = SmtpHandler.handle_data_line(handler, ".")

      assert code == 250
      # Note: We can't easily test EmailStorage.save was called without mocking
      # But we can verify the response indicates success
    end
  end

  describe "integration test - full SMTP conversation" do
    test "handles complete SMTP session" do
      handler = SmtpHandler.new()

      # HELO
      {handler, {code, _}} = SmtpHandler.handle_line(handler, "HELO client.example.com")
      assert code == 250

      # MAIL FROM
      {handler, {code, _}} = SmtpHandler.handle_line(handler, "MAIL FROM:<sender@example.com>")
      assert code == 250

      # RCPT TO
      {handler, {code, _}} = SmtpHandler.handle_line(handler, "RCPT TO:<recipient@example.com>")
      assert code == 250

      # DATA
      {handler, {code, _}} = SmtpHandler.handle_line(handler, "DATA")
      assert code == 354

      # Email content
      {handler, nil} = SmtpHandler.handle_data_line(handler, "Subject: Test")
      {handler, nil} = SmtpHandler.handle_data_line(handler, "")
      {handler, nil} = SmtpHandler.handle_data_line(handler, "Hello World!")

      # End of data
      {handler, {code, _}} = SmtpHandler.handle_data_line(handler, ".")
      assert code == 250

      # QUIT
      {_handler, {code, _}} = SmtpHandler.handle_line(handler, "QUIT")
      assert code == 221
    end
  end
end

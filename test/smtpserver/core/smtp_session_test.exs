defmodule Smtpserver.Core.SmtpSessionTest do
  use ExUnit.Case
  alias Smtpserver.Core.SmtpSession
  alias Smtpserver.Core.SmtpCommand

  describe "new/0" do
    test "creates a new session with initial state" do
      session = SmtpSession.new()

      assert session.state == :connected
      assert session.client_domain == nil
      assert session.mail_from == nil
      assert session.rcpt_to == []
      assert session.data == nil
    end
  end

  describe "handle_command/2 - HELO flow" do
    test "handles HELO command from connected state" do
      session = SmtpSession.new()
      command = %{command: :helo, domain: "client.example.com"}

      {:ok, new_session} = SmtpSession.handle_command(session, command)

      assert new_session.state == :greeted
      assert new_session.client_domain == "client.example.com"
    end

    test "rejects HELO command from non-connected state" do
      session = %{SmtpSession.new() | state: :greeted}
      command = %{command: :helo, domain: "client.example.com"}

      assert {:error, :invalid_transition} = SmtpSession.handle_command(session, command)
    end
  end

  describe "handle_command/2 - MAIL FROM flow" do
    test "handles MAIL FROM command from greeted state" do
      session = %{SmtpSession.new() | state: :greeted, client_domain: "client.com"}
      command = %{command: :mail_from, address: "sender@example.com"}

      {:ok, new_session} = SmtpSession.handle_command(session, command)

      assert new_session.state == :mail_from
      assert new_session.mail_from == "sender@example.com"
    end

    test "rejects MAIL FROM command from connected state" do
      session = SmtpSession.new()
      command = %{command: :mail_from, address: "sender@example.com"}

      assert {:error, :invalid_transition} = SmtpSession.handle_command(session, command)
    end

    test "allows MAIL FROM to reset from mail_from state" do
      session = %{SmtpSession.new() | state: :mail_from, mail_from: "old@example.com"}
      command = %{command: :mail_from, address: "new@example.com"}

      {:ok, new_session} = SmtpSession.handle_command(session, command)

      assert new_session.state == :mail_from
      assert new_session.mail_from == "new@example.com"
      # Should reset recipients
      assert new_session.rcpt_to == []
    end
  end

  describe "handle_command/2 - RCPT TO flow" do
    test "handles RCPT TO command from mail_from state" do
      session = %{SmtpSession.new() | state: :mail_from, mail_from: "sender@example.com"}
      command = %{command: :rcpt_to, address: "recipient@example.com"}

      {:ok, new_session} = SmtpSession.handle_command(session, command)

      assert new_session.state == :rcpt_to
      assert new_session.rcpt_to == ["recipient@example.com"]
    end

    test "handles multiple RCPT TO commands" do
      session = %{SmtpSession.new() | state: :rcpt_to, rcpt_to: ["first@example.com"]}
      command = %{command: :rcpt_to, address: "second@example.com"}

      {:ok, new_session} = SmtpSession.handle_command(session, command)

      assert new_session.state == :rcpt_to
      assert Enum.sort(new_session.rcpt_to) == ["first@example.com", "second@example.com"]
    end

    test "handles RCPT TO commands with no recipients" do
      session = %{SmtpSession.new() | state: :mail_from}
      command = %{command: :rcpt_to}

      assert {:error, :invalid_command} = SmtpSession.handle_command(session, command)
    end

    test "rejects RCPT TO command from connected state" do
      session = SmtpSession.new()
      command = %{command: :rcpt_to, address: "recipient@example.com"}

      assert {:error, :invalid_transition} = SmtpSession.handle_command(session, command)
    end
  end

  describe "handle_command/2 - DATA flow" do
    test "handles DATA command from rcpt_to state" do
      session = %{SmtpSession.new() | state: :rcpt_to, rcpt_to: ["recipient@example.com"]}
      command = %{command: :data}

      {:ok, new_session} = SmtpSession.handle_command(session, command)

      assert new_session.state == :data
    end

    test "rejects DATA command from mail_from state (no recipients)" do
      session = %{SmtpSession.new() | state: :mail_from}
      command = %{command: :data}

      assert {:error, :invalid_transition} = SmtpSession.handle_command(session, command)
    end

    test "rejects DATA command from connected state" do
      session = SmtpSession.new()
      command = %{command: :data}

      assert {:error, :invalid_transition} = SmtpSession.handle_command(session, command)
    end
  end

  describe "handle_command/2 - QUIT flow" do
    test "handles QUIT command from any state" do
      states = [:connected, :greeted, :mail_from, :rcpt_to, :data]
      command = %{command: :quit}

      for state <- states do
        session = %{SmtpSession.new() | state: state}
        {:ok, new_session} = SmtpSession.handle_command(session, command)
        assert new_session.state == :finished
      end
    end
  end

  describe "handle_command/2 - unknown commands" do
    test "rejects unknown commands" do
      session = SmtpSession.new()
      command = %{command: :unknown, raw: "INVALID COMMAND"}

      assert {:error, :invalid_command} = SmtpSession.handle_command(session, command)
    end
  end

  describe "valid_transition?/2" do
    test "validates HELO transition from connected state" do
      command = %{command: :helo, domain: "example.com"}
      assert SmtpSession.valid_transition?(:connected, command) == true
      assert SmtpSession.valid_transition?(:greeted, command) == false
    end

    test "validates MAIL FROM transition from greeted state" do
      command = %{command: :mail_from, address: "sender@example.com"}
      assert SmtpSession.valid_transition?(:greeted, command) == true
      # Allow reset
      assert SmtpSession.valid_transition?(:mail_from, command) == true
      assert SmtpSession.valid_transition?(:connected, command) == false
    end

    test "validates RCPT TO transition from mail_from and rcpt_to states" do
      command = %{command: :rcpt_to, address: "recipient@example.com"}
      assert SmtpSession.valid_transition?(:mail_from, command) == true
      assert SmtpSession.valid_transition?(:rcpt_to, command) == true
      assert SmtpSession.valid_transition?(:connected, command) == false
    end

    test "validates DATA transition from rcpt_to state only" do
      command = %{command: :data}
      assert SmtpSession.valid_transition?(:rcpt_to, command) == true
      assert SmtpSession.valid_transition?(:mail_from, command) == false
      assert SmtpSession.valid_transition?(:connected, command) == false
    end

    test "validates QUIT transition from any state" do
      command = %{command: :quit}
      states = [:connected, :greeted, :mail_from, :rcpt_to, :data]

      for state <- states do
        assert SmtpSession.valid_transition?(state, command) == true
      end
    end
  end

  describe "ready_for_data?/1" do
    test "returns true when session has mail_from and at least one rcpt_to" do
      session = %{
        SmtpSession.new()
        | mail_from: "sender@example.com",
          rcpt_to: ["recipient@example.com"]
      }

      assert SmtpSession.ready_for_data?(session) == true
    end

    test "returns false when session has no mail_from" do
      session = %{
        SmtpSession.new()
        | rcpt_to: ["recipient@example.com"]
      }

      assert SmtpSession.ready_for_data?(session) == false
    end

    test "returns false when session has no rcpt_to" do
      session = %{
        SmtpSession.new()
        | mail_from: "sender@example.com"
      }

      assert SmtpSession.ready_for_data?(session) == false
    end

    test "returns false when session has empty rcpt_to list" do
      session = %{
        SmtpSession.new()
        | mail_from: "sender@example.com",
          rcpt_to: []
      }

      assert SmtpSession.ready_for_data?(session) == false
    end
  end
end

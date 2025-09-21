defmodule Smtpserver.EmailStorageTest do
  use ExUnit.Case
  alias Smtpserver.EmailStorage
  alias Smtpserver.Core.Email

  setup do
    # Clean up test directory before each test
    path = Application.get_env(:smtpserver, :email_storage_path)
    File.rm_rf(path)
    :ok
  end

  describe "storage_path/0" do
    test "returns storage directory path" do
      path = EmailStorage.storage_path()
      assert is_binary(path)
      assert String.length(path) > 0
    end
  end

  describe "ensure_storage_dir/0" do
    test "creates storage directory if it doesn't exist" do
      # Ensure directory doesn't exist
      storage_path = EmailStorage.storage_path()
      File.rm_rf(storage_path)
      refute File.exists?(storage_path)

      assert :ok = EmailStorage.ensure_storage_dir()
      assert File.exists?(EmailStorage.storage_path())
      assert File.dir?(EmailStorage.storage_path())
    end

    test "succeeds if directory already exists" do
      storage_path = EmailStorage.storage_path()
      File.mkdir_p!(storage_path)
      assert File.exists?(storage_path)

      assert :ok = EmailStorage.ensure_storage_dir()
    end
  end

  describe "save/1" do
    setup do
      EmailStorage.ensure_storage_dir()
      :ok
    end

    test "saves email to disk and returns file path" do
      email = Email.new("sender@example.com", ["recipient@example.com"], "Hello World")

      assert {:ok, file_path} = EmailStorage.save(email)
      assert is_binary(file_path)
      assert File.exists?(file_path)
    end

    test "saves email with unique filename based on ID" do
      email = Email.new("sender@example.com", ["recipient@example.com"], "Hello World")

      {:ok, file_path} = EmailStorage.save(email)
      assert String.contains?(file_path, email.id)
    end

    test "saves email content in readable format" do
      email = Email.new("sender@example.com", ["recipient@example.com"], "Hello World")

      {:ok, file_path} = EmailStorage.save(email)
      content = File.read!(file_path)

      # Should contain email metadata and data
      assert String.contains?(content, email.from)
      assert String.contains?(content, "recipient@example.com")
      assert String.contains?(content, email.data)
      assert String.contains?(content, email.id)
    end

    test "handles multiple recipients" do
      recipients = ["user1@example.com", "user2@example.com", "user3@example.com"]
      email = Email.new("sender@example.com", recipients, "Hello All")

      {:ok, file_path} = EmailStorage.save(email)
      content = File.read!(file_path)

      for recipient <- recipients do
        assert String.contains?(content, recipient)
      end
    end

    test "returns error when parent directory cannot be created" do
      original_path = Application.get_env(:smtpserver, :email_storage_path)

      impossible_path = "/nonexistent/deeply/nested/path/that/cannot/be/created"
      Application.put_env(:smtpserver, :email_storage_path, impossible_path)

      email = Email.new("sender@example.com", ["recipient@example.com"], "Hello World")
      assert {:error, reason} = EmailStorage.save(email)
      assert reason == :enoent

      Application.put_env(:smtpserver, :email_storage_path, original_path)
    end
  end

  describe "load/1" do
    setup do
      EmailStorage.ensure_storage_dir()
      :ok
    end

    test "loads previously saved email" do
      original_email = Email.new("sender@example.com", ["recipient@example.com"], "Hello World")
      {:ok, _file_path} = EmailStorage.save(original_email)

      assert {:ok, loaded_email} = EmailStorage.load(original_email.id)

      assert loaded_email.id == original_email.id
      assert loaded_email.from == original_email.from
      assert loaded_email.to == original_email.to
      assert loaded_email.data == original_email.data
      assert loaded_email.received_at == original_email.received_at
    end

    test "returns error for non-existent email ID" do
      non_existent_uuid = "550e8400-e29b-41d4-a716-446655440000"
      assert {:error, :not_found} = EmailStorage.load(non_existent_uuid)
    end

    test "returns error for invalid email ID format" do
      assert {:error, :invalid_id} = EmailStorage.load("")
      assert {:error, :invalid_id} = EmailStorage.load("../../../etc/passwd")
    end
  end

  describe "list_emails/0" do
    setup do
      EmailStorage.ensure_storage_dir()
      :ok
    end

    test "returns empty list when no emails stored" do
      assert {:ok, []} = EmailStorage.list_emails()
    end

    test "returns list of email IDs after saving emails" do
      email1 = Email.new("sender1@example.com", ["recipient@example.com"], "Email 1")
      email2 = Email.new("sender2@example.com", ["recipient@example.com"], "Email 2")

      EmailStorage.save(email1)
      EmailStorage.save(email2)

      assert {:ok, email_ids} = EmailStorage.list_emails()
      assert length(email_ids) == 2
      assert email1.id in email_ids
      assert email2.id in email_ids
    end

    test "only returns valid email files" do
      # Save a valid email
      email = Email.new("sender@example.com", ["recipient@example.com"], "Valid Email")
      EmailStorage.save(email)

      # Create an invalid file in storage directory
      storage_path = EmailStorage.storage_path()
      File.write!(Path.join(storage_path, "invalid.txt"), "not an email")

      assert {:ok, email_ids} = EmailStorage.list_emails()
      assert length(email_ids) == 1
      assert email.id in email_ids
    end
  end
end

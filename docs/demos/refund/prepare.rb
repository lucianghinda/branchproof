# frozen_string_literal: true

require "fileutils"

# Called only in a fresh temporary directory.
Dir.mkdir("lib")
Dir.mkdir("test")
FileUtils.cp(File.join(__dir__, "payment_test.rb"), "test")
FileUtils.cp(File.join(__dir__, "measure.rb"), ".")
FileUtils.cp(File.join(__dir__, "agent.rb"), ".")
FileUtils.cp(File.join(__dir__, "dispute.rb"), ".")
source = File.read(File.join(__dir__, "payment.rb"))
File.write("lib/payment.rb", source.sub(" && !disputed", ""))
system("git", "init", "-q", exception: true)
system("git", "add", "lib", "test", exception: true)
system("git", "-c", "user.name=Demo", "-c", "user.email=demo@example.org",
       "commit", "-qm", "Allow paid payments to be refunded once", exception: true)
File.write("lib/payment.rb", source)

cask "devsweep" do
  version "0.1.0"
  sha256 "285bfd67be76796593f6e6a8eb5f6dc1cb3b0d0f4f32727ab5099293e6abc347"

  url "https://github.com/LahiruChathuranga/DevSweep/releases/download/v#{version}/DevSweep-#{version}.dmg"
  name "DevSweep"
  desc "Calm, native macOS disk cleaner built exclusively for developers"
  homepage "https://github.com/LahiruChathuranga/DevSweep"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :sonoma

  app "DevSweep.app"

  zap trash: [
    "~/Library/Application Support/DevSweep",
    "~/Library/Caches/com.devsweep.app",
    "~/Library/Preferences/com.devsweep.app.plist",
    "~/Library/Saved Application State/com.devsweep.app.savedState",
  ]
end

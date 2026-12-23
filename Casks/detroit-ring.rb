cask "detroit-ring" do
  version "2.0.0"
  sha256 "dc983f17e362a498f39ebdef314ff7e573adfef70602d475ad5db90fe632fd43"

  url "https://github.com/lhysilicon/detroit-ring/releases/download/v#{version}/DetroitRing.zip"
  name "Detroit Ring"
  desc "Android LED from Detroit: Become Human as status light for Claude Code sessions"
  homepage "https://github.com/lhysilicon/detroit-ring"

  depends_on macos: :ventura

  app "DetroitRing.app"
  binary "#{appdir}/DetroitRing.app/Contents/MacOS/DetroitRing", target: "detroit-ring"

  # The app is not notarized by Apple (that takes a paid account); without this, macOS refuses the first launch.
  postflight_steps do
    run "/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", "{{appdir}}/DetroitRing.app"], must_succeed: false
  end

  # An app that Homebrew was able to quit is opened again after an upgrade. The signal only counts when it is uninstalled.
  uninstall quit:   "com.detroitring.app",
            signal: ["TERM", "com.detroitring.app"]

  zap trash: [
    "~/.detroit-ring",
    "~/Library/Preferences/com.detroitring.app.plist",
  ]
end

platform :android do
  before_all do |_lane, options|
    path = File.join(APP_ROOT, "release-notes", "#{options[:version]}.txt")
    bullets = !File.file?(path) || File.read(path, encoding: "UTF-8").strip.lines.all? { |line| line.match?(/\A- [^\s*+-]/) }
    UI.user_error!("Start every line of the release notes with \"- \"") unless bullets
  end
end

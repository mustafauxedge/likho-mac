# লিখো — Likho (Mac)

**যেকোনো app-এ text select করুন, এক tap-এ grammar ঠিক, বাংলা–English অনুবাদ, rewrite।**

WhatsApp, Slack, browser, Notes — যেখানেই লিখুন, text select করলেই ছোট্ট একটা pill আসে: **লিখো | ⇄**। "লিখো" চাপলে panel খোলে, ⇄ চাপলে সরাসরি অনুবাদ হয়ে লেখাটা বদলে যায়। Copy-paste লাগে না।

- সম্পূর্ণ **free ও open source** (MIT License)
- নিজের **free Gemini API key** দিয়ে চলে — key শুধু আপনার Mac-এর Keychain-এ থাকে, কোথাও পাঠানো হয় না

## Features

- **Grammar fix** — ভুল ঠিক করে, কোন শব্দ বদলালো highlight করে দেখায়
- **বাংলা → English** আর **English → বাংলা** অনুবাদ (দুটো দিকই)
- **এক tap-এ অনুবাদ-বদল (⇄)** — panel না খুলেই select করা লেখা অনুবাদ হয়ে জায়গাতেই বসে যায়
- **Rewrite** — Professional / Friendly / Concise / Formal tone-এ আবার লেখা
- **Replace** — ফলাফল সরাসরি লেখার জায়গায় বসিয়ে দেয়, চাইলে edit-ও করা যায়
- Pill আসে **শুধু text select করলে** — লেখার সময় কখনো বিরক্ত করে না
- Hotkey: `⌘⇧G` grammar, `⌘⇧T` অনুবাদ, `⌘⇧R` rewrite, `⌘⏎` replace, `⌘1–4` action বদল, `Esc` বন্ধ

## আগে যা লাগবে

1. **macOS 13 বা তার বেশি**
2. **Xcode Command Line Tools** (পুরো Xcode লাগবে না)। না থাকলে Terminal-এ:
   ```
   xcode-select --install
   ```
3. **Free Gemini API key** — [aistudio.google.com](https://aistudio.google.com) → "Get API key" → key copy করুন

## Install

GitHub থেকে এই repo download করে (Code → Download ZIP), unzip করে Terminal-এ folder-এর ভিতরে গিয়ে:

```
./build.sh --install
open /Applications/Likho.app
```

প্রথমবার খুলতে Finder → Applications → **Likho-তে right-click → Open** (নিজে build করা app বলে macOS একবার জিজ্ঞেস করবে)।

তারপর app-এর **Settings**-এ Gemini API key paste করে Save করুন। ব্যস।

## Accessibility permission (জরুরি)

Select করা text পড়তে macOS-এর Accessibility permission লাগে। App প্রথমবার চাইবে — allow করুন। না এলে: **System Settings → Privacy & Security → Accessibility → Likho On**।

### Permission দিয়েও pill আসছে না? (সবচেয়ে common সমস্যা)

নতুন build install করার পর permission toggle On দেখালেও কাজ নাও করতে পারে — এটা macOS-এর signing-এর কারণে হয়। এই ক্রমে ঠিক করুন, একটাও বাদ দেবেন না:

1. Likho **Quit** করুন
2. System Settings → Privacy & Security → Accessibility থেকে **Likho remove করুন** (− button)
3. Likho আবার **open** করুন
4. App-এর ভিতর থেকে permission চাওয়ার button চাপুন (Settings-এ আছে)
5. **Allow** করুন
6. Likho **Quit করে আবার open** করুন
7. এবার text select করে test করুন

## সমস্যা ও সমাধান

| সমস্যা | সমাধান |
|---|---|
| `swift: command not found` | Command Line Tools নেই — `xcode-select --install` চালান |
| Build error | পুরো error লেখাটা copy করে GitHub issue-তে দিন |
| Pill আসে না | Accessibility permission উপরের ক্রমে আবার দিন; Settings-এ selection pill toggle On আছে কিনা দেখুন |
| Pill-এ "লিখো" লেখা dots হয়ে যায় | পুরনো version — v1.7-এ fix করা, নতুন build install করুন |
| অনুবাদ/grammar কাজ করে না | Settings-এ API key ঠিকমতো paste হয়েছে কিনা দেখুন; free quota শেষ হলে পরদিন আবার চলবে |
| লেখার সময় pill আসে | হওয়ার কথা না — pill শুধু select করলেই আসে। এলে version update করুন |
| Replace হয় না | কিছু app-এ replace সম্ভব না, তখন Copy করে paste করুন |

## Privacy

- API key শুধু আপনার Mac-এর **Keychain**-এ থাকে
- Select করা text শুধু আপনার নিজের Gemini key দিয়ে Google-এ যায়, অন্য কোথাও না
- কোনো tracking, কোনো account নেই

## License

MIT — free ব্যবহার, বদল, share সব করা যাবে।

---

*Android version আলাদা repo-তে: likho-android*

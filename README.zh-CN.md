<h1 align="center">Detroit Ring · 底特律圆环</h1>

<p align="center">
  给每个 Claude Code 会话亮一圈灯，就是《底特律：化身为人》里仿生人太阳穴上的那一圈。<br>
  <b>绿灯就是真的做完了，不只是话说完了。</b>
</p>

<p align="center">
  <img src="docs/demo.zh.webp" width="800" alt="话说完了，两个子 agent 还在干活，环仍是蓝的；都做完才变绿。另一个环变成琥珀色，点一下，只有那个终端窗口到最前面。">
</p>

<p align="center">
  macOS 13 及以上，苹果芯片和 Intel 都行 · 不装钩子，不改配置，不联网 · <a href="README.md">English</a>
</p>

```sh
curl -fsSL https://raw.githubusercontent.com/lhysilicon/detroit-ring/main/install.sh | bash
```

装完就能用：一个程序，外加一条 `detroit-ring` 命令。已经开着的会话马上有环，因为 Claude Code 自己给每个会话记着一份状态，环去读它就行。

系统会问两件事：能不能发通知；第一次点环时，能不能控制你的终端，好把那个窗口叫到最前面。都不答应，灯照样亮。

想更新，把上面那条命令再跑一遍。程序从不联网，出了新版它不会知道，可以让 GitHub 通知你（Watch → Custom → Releases）。想卸载就运行 `detroit-ring uninstall`：程序进废纸篓，设置、登录项和授权一起清掉。

<details>
<summary>用 Homebrew，或者手动装</summary>

```sh
brew tap lhysilicon/detroit-ring https://github.com/lhysilicon/detroit-ring
brew install --cask lhysilicon/detroit-ring/detroit-ring
```

手动装：到 [Releases](https://github.com/lhysilicon/detroit-ring/releases/latest) 下载 `DetroitRing.zip`，解压到「应用程序」。这个程序免费，没有经过苹果公证（公证要付费账号），所以浏览器下载的那份会被系统拦下。先打开一次，一小时内到「系统设置 → 隐私与安全性」点「仍要打开」；或者运行 `xattr -dr com.apple.quarantine /Applications/DetroitRing.app`。另外两种装法不会被拦。要更新，先退出，再用新的那份换掉。

用 Homebrew 装的，更新用 `brew upgrade --cask detroit-ring`。`detroit-ring` 这条命令，Homebrew 会自己放好；用一条命令装的，会链接到 `~/.local/bin`，前提是它在你的 PATH 里。别的情况就用 `/Applications/DetroitRing.app/Contents/MacOS/DetroitRing` 代替（你的账号写不了 `/Applications` 的话，程序在 `~/Applications`）。
</details>

## 灯的意思

| &nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;| 灯 | 意思 |
|:-:|---|---|
| <img src="docs/ring-working.webp" width="56" alt="转动的蓝环"> | **蓝，在转** | 在干活。 |
| <img src="docs/ring-lights.webp" width="56" alt="蓝环外有两颗绕行的小光点"> | **蓝，外面有小光点绕着转** | 子 agent 还在跑，一个一颗；话说完以后，没跑完的后台命令也是一条一颗。最多六颗。Claude 可能已经说完了话，活还没完。 |
| <img src="docs/ring-waiting.webp" width="56" alt="琥珀色的环"> | **琥珀** | 在等你：要权限、有问题要问，或者计划等你点头。 |
| <img src="docs/ring-done.webp" width="56" alt="绿环"> | **绿** | 做完了，后台的活也算在内。一直亮到你看过。 |
| <img src="docs/ring-error.webp" width="56" alt="红环"> | **红** | 接口报错停下了，也亮到你看过。 |
| <img src="docs/ring-idle.webp" width="56" alt="暗蓝的环"> | **暗** | 闲着，没有新东西要看。 |

游戏里这圈灯只有蓝、黄、红三种颜色。绿色是我们加的：总得有人告诉你，活干完了。

## 为什么强调「真的做完」

Claude Code 常常话已经说完，它派出去的子 agent 和后台命令还在跑。跟着对话走的灯这时候就绿了，你切回去一看，东西还没好。

这种事你自己碰到多少次？下面这条命令只读你电脑上的对话记录，数给你看：

```console
$ detroit-ring audit
你最近 7 天的 Claude Code，只在这台电脑上读：

  552 次   Claude 说完了话
  386 次   其实没做完，后台还有活在跑（69%）
  8 分钟   通常还要再跑这么久（中位数）
  9 分钟   做完以后，通常等你这么久（中位数）

话一说完就变绿的灯，会骗你 386 次。这一盏会等到真做完。
```

这是真实的一周，用得比较重，你的数会不一样。监视文件的命令和 `npm run dev` 不算，没跑完就被停掉的也不算。

开着不关的开发服务器不会让环一直蓝下去：它守着端口、半分钟没干别的，环就变绿，外面留一颗小光点，卡片上写着「还开着：npm run dev（端口 5173）」。

## 怎么用

**点一下环**，那个会话的窗口就到最前面，可以直接打字。只叫出这一个，不会把终端的所有窗口都翻上来。

**按 ⌃⌥D**，去下一个需要你的会话：先是等你回答等得最久的，然后是报错的，再是做完了你还没看的。接着按就去下一个。没人需要你的时候，每个环会报一遍自己的名字：

<p align="center"><img src="docs/names.zh.webp" width="440" alt="每个环旁边写着它的会话标题和状态"></p>

**鼠标停在环上**，能看到你本来要切过去才能看到的那一行：它想跑什么命令，问了你什么，或者结论是什么。

<p align="center"><img src="docs/cards.zh.webp" width="720" alt="三张卡片：等你点头的命令、一个问题、一个做完的会话的最后一句话"></p>

**别的活也能有一个环。** 跑着是蓝的，成了变绿，没成变红：

```sh
detroit-ring run make test
detroit-ring set backup working "夜间备份"   # 写在脚本里；完事后 set backup done
detroit-ring next                        # 等于按 ⌃⌥D，可以绑到你自己的快捷键上
```

这一条灯想拖到哪儿就拖到哪儿。**右键**里有通知、登录时打开、共享屏幕时藏起标题、隐藏和显示所有终端窗口。玩过游戏的话，彩蛋就别关了。

## 点一下能到哪

| 终端 | 点一下，叫出来的是 |
|---|---|
| Terminal、iTerm2、Ghostty 1.4 及以上 | 准确的窗口和标签页 |
| WezTerm | 准确的标签页；它的窗口都在当前桌面上时，窗口也准 |
| kitty | 同上，前提是配置里开了 `allow_remote_control` 和 `listen_on`；没开就只把程序带到最前面 |
| 上面这些里的 tmux | 准确的窗格，窗口也对 |
| VS Code、Cursor、Zed、JetBrains、Warp、旧版 Ghostty 等 | 程序到最前面，标签页自己挑 |

Terminal、iTerm2、Ghostty 和 tmux 在 GitHub 的 Mac 上实测，WezTerm 和 kitty 在真机上手工试过。点了没到对的地方，请告诉我们。

要是没允许它控制终端，卡片上会写明去哪里改。

## 它读什么，不碰什么

- 读 Claude Code 自己放在 `~/.claude/sessions` 里的状态文件，再读对话记录的末尾，拿标题和最后一句话。遇到不认识的状态，先用 `claude agents --json` 核一遍；还是不行就暗下来，卡片上写明原因。
- Claude Code 的东西一样不改：没有钩子，不动 `settings.json`，也不包装 `claude` 命令。
- 从不联网。程序里没有任何联网的代码，也不收集数据。
- 几乎不耗电：五个环一起转，大约占一个处理器核的 1%。每种转法只画一遍，之后由系统循环播放。
- 需要 Claude Code 2.1.145 以上（2026 年 5 月）。
- 脚本跑的会话（`claude -p`、SDK）和嵌在别的会话里的会话，不出环。
- `detroit-ring uninstall` 会把程序、设置、登录项和授权一起清掉。（用 Homebrew 装的，它清掉其余的，程序本身留给 `brew uninstall`。）

## 自己编译

有命令行工具就够，没有别的依赖。

```sh
git clone https://github.com/lhysilicon/detroit-ring && cd detroit-ring
tests/run.sh && ./build.sh install
```

Intel 版跑过同样的测试，但还没在真的 Intel Mac 屏幕上看过。

每一步怎么判断、怎么给别的程序加环、改东西从哪下手，都写在 [How it works](docs/HOW-IT-WORKS.md)（英文）。欢迎提问题和改动，尤其是「灯的颜色不对」：把 `detroit-ring status` 的输出贴上来就行，里面有文件夹名和程序名，没有标题、对话内容，也没有完整的命令。

## 说明

爱好者作品，全部自己画的，没有用游戏里的素材。“Detroit: Become Human” 是 Sony Interactive Entertainment Europe 的商标。本项目与 Sony、Quantic Dream、Anthropic 没有关系，也未获它们认可。[MIT 许可](LICENSE)。

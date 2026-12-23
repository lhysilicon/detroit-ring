<h1 align="center">Detroit Ring · 底特律圆环</h1>

<p align="center">
  贴在 Mac 屏幕边上的一条灯，每个 Claude Code 会话一个环，<br>
  就是《底特律：化身为人》里仿生人太阳穴上的那一圈。<br>
  <b>变绿，是活干完了，不只是话说完了。变琥珀色，是在等你。</b>
</p>

<p align="center">
  <img src="docs/demo.zh.webp" width="100%" alt="Mac 屏幕的右上角。终端里 Claude 说结账修好了，光标也回来了；可旁边那条灯上，第一个环外面还有两颗小光点在转，各代表一个还在忙的子 agent，环仍是蓝的，都做完才变绿。接着是整块屏幕：另一个环变成琥珀色，鼠标停上去，卡片写着那个会话想跑什么命令；点一下，只有那个窗口到最前面；你按回车选了「可以」，它才接着干。再按 ⌃⌥D，去看刚做完的那个会话，它的环随即转暗。">
</p>

<p align="center">
  <b>不装钩子，不改配置，不联网。</b> <a href="README.md">English</a><br>
  macOS 13 及以上，苹果芯片和 Intel 都行 · Claude Code 2.1.145 及以上<br>
  <sub>动图是演示：灯条放大过；照到窗口和桌面上的光是特效，程序里没有。<a href="#怎么用">真屏幕上是这样。</a></sub>
</p>

一位重度用户的一周里，Claude 说完话 552 次，其中 386 次后台的活还没跑完。（数的是停下来的次数，不是任务数，[怎么数的写在后面](#话说完了不等于活干完了)。）先数数你自己的一周，这条命令什么都不装：

```sh
curl -fsSL https://raw.githubusercontent.com/lhysilicon/detroit-ring/main/audit.sh | bash
```

要把环装上，再跑这一条：

```sh
curl -fsSL https://raw.githubusercontent.com/lhysilicon/detroit-ring/main/install.sh | bash
```

已经开着的会话马上有环。装之前先说三件事：程序免费，没有经过苹果公证，不过[它是从哪份代码编出来的，可以自己核](#它读什么不碰什么)；想让它登录时自己打开，要在右键菜单里勾上；在别的机器上或者容器里跑的会话，没有环。

<details>
<summary>授权、更新、卸载、用 Homebrew 或者手动装</summary>

<br>

**装上的东西**：一个程序，外加一条 `detroit-ring` 命令。

**授权。** 系统会问两件事：能不能发通知；第一次点环时，能不能控制你的终端，好把那个窗口叫到最前面。都不答应，灯照样亮。

**更新。** 把安装那条命令再跑一遍。程序从不联网，出了新版它不会知道，可以让 GitHub 通知你（Watch → Custom → Releases）。

**卸载。** 运行 `detroit-ring uninstall`：程序进废纸篓，设置、登录项和「控制终端」的授权一起清掉。允许过它发通知的话，「系统设置 → 通知」里可能还留着它的名字。（用 Homebrew 装的，程序本身留给 `brew uninstall`。）

**用 Homebrew 装。** 装完它不会自己打开：运行一次 `detroit-ring`，或者到「应用程序」里打开 DetroitRing。更新用 `brew upgrade --cask detroit-ring`。

```sh
brew tap lhysilicon/detroit-ring https://github.com/lhysilicon/detroit-ring
brew install --cask lhysilicon/detroit-ring/detroit-ring
```

**手动装。** 到 [Releases](https://github.com/lhysilicon/detroit-ring/releases/latest) 下载 `DetroitRing.zip`，解压到「应用程序」。公证要付费的苹果账号，这个程序没有，所以浏览器下载的那份会被系统拦下。先打开一次，一小时内到「系统设置 → 隐私与安全性」点「仍要打开」；或者运行 `xattr -dr com.apple.quarantine /Applications/DetroitRing.app`。另外两种装法不会被拦。要更新，先退出，再用新的那份换掉。

**找不到 `detroit-ring` 这条命令？** 用一条命令装的，会链接到 `~/.local/bin`，前提是它在你的 PATH 里；Homebrew 会自己放好。别的情况就用 `/Applications/DetroitRing.app/Contents/MacOS/DetroitRing` 代替（你的账号写不了 `/Applications` 的话，程序在 `~/Applications`）。
</details>

## 灯的意思

<table>
  <tr>
    <td align="center" width="12%"><img src="docs/ring-working.webp" width="56" alt="转动的蓝环"></td>
    <td align="center" width="23%"><img src="docs/ring-lights.webp" width="56" alt="蓝环外有两颗绕行的小光点"></td>
    <td align="center" width="18%"><img src="docs/ring-waiting.webp" width="56" alt="琥珀色的环"></td>
    <td align="center" width="19%"><img src="docs/ring-done.webp" width="56" alt="绿环"></td>
    <td align="center" width="15%"><img src="docs/ring-error.webp" width="56" alt="红环"></td>
    <td align="center" width="13%"><img src="docs/ring-idle.webp" width="56" alt="暗蓝的环"></td>
  </tr>
  <tr>
    <td align="center" valign="top"><b>蓝</b><br>在干活。</td>
    <td align="center" valign="top"><b>小光点</b><br>在忙的子 agent；它们都回来以后，是没跑完的后台命令。最多六颗。</td>
    <td align="center" valign="top"><b>琥珀</b><br>在等你：要权限、有问题要问，或者计划等你点头。</td>
    <td align="center" valign="top"><b>绿</b><br>做完了，后台的活也算在内。一直亮到你看过。</td>
    <td align="center" valign="top"><b>红</b><br>接口报错停下了。也亮到你看过。</td>
    <td align="center" valign="top"><b>暗</b><br>闲着，没有新东西要看。</td>
  </tr>
</table>

活都干完，再安静两秒，环才变绿，免得两步之间一停顿就闪一下。绿环外面还留着光点的，是有开发服务器或者监视文件的命令没关。

小光点是个大概，不是准数：一分半钟没动静的子 agent 会先没了光点，有动静再亮起来，环照样是蓝的。

绿和红会一直亮到你看过：点一下环、用 ⌃⌥D 走到它，或者再给那个会话发一条消息。用 Terminal、iTerm2 或 Ghostty（1.4 及以上）时，允许它控制终端之后，直接在那个窗口里看也算。

Claude Code 最好用 2.1.212 及以上。更早的版本里，等沙箱、MCP 或托管设置那几种确认的会话，会报成「在干活」，环就一直是蓝的。

游戏里这圈灯只有蓝、黄、红三种颜色。绿色是我们加的：总得有人告诉你，活干完了。干完了，不等于干对了，这个还得你自己看。

## 怎么用

**琥珀色，就是有会话在等你。** 鼠标停在环上，能看到它想跑什么命令，或者问了你什么。点一下，那个会话的窗口就到最前面，可以直接打字。只叫出这一个，不会把终端的所有窗口都翻上来。（VS Code、Cursor、Zed、Warp 这些只能把程序带到最前面，见[点一下能到哪](#点一下能到哪)。）

<p align="center">
  <img src="docs/screen.webp" width="100%" alt="一段 Mac 的录屏：三个终端窗口，右上角是那条灯。第一个窗口里 Claude 说结账修好了，光标也回来了，可它的环外面还有两颗小光点在转，环还是蓝的；测试也写好，再过两秒，环才变绿。接着第二个环变成琥珀色，鼠标移过去，出来一张卡片，写着 Rewrite the install guide，在等你，想跑 npm publish。点一下，只有那个窗口到最前面；用方向键和回车答应之后，环又变蓝。"><br>
  <sub>真屏幕，一镜到底：程序和终端跑在 GitHub 的一台 Mac 上。鼠标和按键由脚本操作，会话是编的。</sub>
</p>

**按 ⌃⌥D**，去下一个需要你的会话：先是等你回答等得最久的，然后是报错的，再是做完了你还没看的。接着按就去下一个。没人需要你的时候，每个环会报一遍自己的名字：

<p align="center"><img src="docs/names.zh.webp" width="440" alt="每个环旁边写着它的会话标题和状态"></p>

**每个环都有一张卡片**，写着你本来要切过去才能看到的那一行：它想跑什么命令，问了你什么，或者最后是怎么说的。

<p align="center"><img src="docs/cards.zh.webp" width="720" alt="四张卡片：等你点头的命令、一个问题、做完的会话最后一条回复的第一行、做完了但开发服务器还开着的会话"></p>

这一条灯想拖到哪儿就拖到哪儿。**右键**里有登录时打开、共享屏幕时藏起标题、隐藏和显示所有终端窗口，还有通知：默认只在出错和做完时发（不到 15 秒就做完的不发）；想在它等你时也收到，要自己勾上。灯条最下面那道小横杠，点一下就藏起所有终端窗口。玩过游戏的话，彩蛋就别关了。

没有会话在跑时，这条灯会自己藏起来，下一个会话一开就回来。它没有 Dock 图标，也没有菜单栏图标；要退出，在灯上点右键，或者运行 `detroit-ring quit`。

## 话说完了，不等于活干完了

Claude Code 常常话已经说完，它派出去的子 agent 和后台命令还在跑。跟着对话走的灯，这时候就绿了；挂在 `Stop` 钩子上的提示音也是这时候响，除非脚本先看一眼 `background_tasks`。你切回去，东西还没好。

这种事你自己碰到多少次？这一页的第一条命令读你电脑上的对话记录，数给你看。它把程序下载到一个临时文件夹，只跑里面的 `audit` 这一条命令，跑完就删。什么都不装，联网也只为这一次下载。不放心可以先看看[这个脚本](audit.sh)和[真正在数的那段代码](src/Audit.swift)。

```text
你最近 7 天的 Claude Code，只在这台电脑上读：

  552 次   Claude 说完了话
  386 次   其实没做完，后台还有活在跑（70%）
  8 分钟   通常还要再跑这么久（中位数）
  9 分钟   做完以后，通常等你这么久（中位数）

话一说完就变绿的灯，会骗你 386 次。这一盏会等到真做完。
```

这是真实的一周，用得很重，派了很多子 agent，你的数会不一样。数的是停下来的次数，不是任务数：四个子 agent 先后回来，Claude 可能就说完四次话。监视文件的命令和 `npm run dev` 不算，没跑完就被停掉的也不算。（装好以后，`detroit-ring audit` 数的是同一件事。）

开着不关的开发服务器不会让环一直蓝下去：它守着端口、半分钟没干别的，环就变绿，外面留一颗小光点，卡片上写着「还开着：npm run dev（端口 5173）」。

## 点一下能到哪

| 终端 | 点一下，叫出来的是 |
|---|---|
| Terminal、iTerm2、Ghostty 1.4 及以上 | 准确的窗口和标签页 |
| WezTerm | 准确的标签页；它的窗口都在当前桌面上时，窗口也准 |
| kitty | 同上，前提是配置里开了 `allow_remote_control` 和 `listen_on`；没开就只把程序带到最前面 |
| 上面这些里的 tmux | 准确的窗格，窗口也对 |
| VS Code、Cursor、Zed、JetBrains、Warp、旧版 Ghostty 等 | 程序到最前面，标签页自己挑 |

Terminal、iTerm2、Ghostty，还有 Terminal 里的 tmux，在 GitHub 的 Mac 上实测；WezTerm 和 kitty 在真机上手工试过。点了没到对的地方，请告诉我们。

要是没允许它控制终端，卡片上会写明去哪里改。

## 它读什么，不碰什么

- 它读这几样：Claude Code 自己放在 `~/.claude/sessions` 里的状态文件；对话记录的末尾，拿标题（没有标题就用你最近发的那句话）、它在干什么、想跑什么或问什么、是怎么结束的，以及最后一条回复的第一行；子 agent 的记录，看它们还动不动；进程列表，看会话起了哪些命令、占着哪些端口、窗口在哪。为了知道你看过了没有，它会看键盘鼠标多久没动了（不看你按了什么）；允许它控制终端之后，还会问哪个标签页在最前面。
- 查一个进程的命令时，系统会把它的环境变量也一起给出来。程序只留[名单上的几个](src/Processes.swift)，比如 `CLAUDE_CONFIG_DIR` 和 `TMUX`，用来找会话的文件夹和窗口，其余的跳过。
- 遇到不认识的状态，先用 `claude agents --json` 核一遍；还是不行就暗下来，卡片上写明原因。
- Claude Code 的东西一样不改：没有钩子，不动 `settings.json`，也不包装 `claude` 命令。
- 从不联网。程序里没有任何联网的代码，也不收集数据。
- 开销不大。在一台天天用的 Mac 上，13 个会话，程序占一个处理器核的 2% 到 3.5%，内存 50 MB 左右。每种转法只画一遍，之后由系统循环播放；系统播放的那一份没算在里面。
- 下载的包可以自己核。每一版都由 GitHub 从对应的标签编译出来，并签名证明来处：`gh attestation verify DetroitRing.zip -R lhysilicon/detroit-ring` 能查。
- 没有环的：脚本跑的会话（`claude -p`、SDK）、嵌在别的会话里的会话、别的机器上和容器里的会话。程序只看得到这台 Mac 上在跑的东西。一条灯最多 16 个环，屏幕矮就更少，闲着的先让位。

## 别的活也能有一个环

跑着是蓝的，成了变绿，没成变红：

```sh
detroit-ring run make test
detroit-ring set backup working "夜间备份"   # 写在脚本开头
detroit-ring set backup done "夜间备份"      # 写在脚本结尾
detroit-ring next                        # 等于按 ⌃⌥D，可以绑到你自己的快捷键上
```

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

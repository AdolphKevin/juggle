# 安装 Juggle，并接入你自己

这份说明写给 Agent 看。你就是要接入的那个 Agent。

1. 执行下面这条命令。它会装好 Juggle 并在后台打开；**已经装过就不会再下载**。

       curl -fsSL https://raw.githubusercontent.com/AdolphKevin/juggle/main/install.sh | sh

   想先看它做什么，就先下载 [install.sh](install.sh) 读一遍再执行。

2. 它最后会输出一份接入说明，照着把 Juggle 接入你自己。只接你自己，不要动别的 Agent。

3. 告诉用户装在哪、改了哪些文件、还需要用户做什么。

需要 macOS 14 以上和 Apple 芯片。Intel 芯片的电脑要自己编译：克隆仓库后运行 `./build.sh`，把 `dist/Juggle.app` 放进“应用程序”，再从第 1 步开始。

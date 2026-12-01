BlitzLLVM installs for you alone, into the folder .local/opt/blitzllvm in your home folder. It needs no administrator password.

To run blitzcc by its name from Terminal, add its folder to your PATH once:

    echo 'export PATH="$HOME/.local/opt/blitzllvm/bin:$PATH"' >> ~/.zprofile

Then open a new Terminal window. blitzcc uses the clang of Apple's Command Line Tools: install them with "xcode-select --install" if you have not yet.

The samples are in ~/.local/opt/blitzllvm/share/blitzllvm/samples and the help in ~/.local/opt/blitzllvm/share/doc/blitzllvm/help.

To uninstall BlitzLLVM, delete the folder ~/.local/opt/blitzllvm.

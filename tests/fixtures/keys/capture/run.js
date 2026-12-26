// Opens VS Code's default keybindings (JSON) and writes its text to KIT_OUT.
const vscode = require('vscode'); const fs = require('fs');
exports.run = async function () {
  await vscode.commands.executeCommand('workbench.action.openDefaultKeybindingsFile');
  for (let i = 0; i < 100 && !vscode.window.activeTextEditor; i++) await new Promise(r => setTimeout(r, 200));
  const ed = vscode.window.activeTextEditor;
  if (!ed) throw new Error('no editor');
  fs.writeFileSync(process.env.KIT_OUT, ed.document.getText());
};

unit MyApp.UI.Main;

interface

uses
  System.Classes,
  Vcl.Controls,
  Vcl.ExtCtrls,
  Vcl.Forms,
  Vcl.StdCtrls;

type
  TfrmMain = class(TForm)
    lblWelcome: TLabel;
    pnlStatus: TPanel;
  protected
    procedure DoCreate; override;
  private
    procedure ShowStatus;
  end;

var
  frmMain: TfrmMain;

implementation

uses
  System.SysUtils,
  mvr.Core.Lang,
  mvr.Core.Version;

{$R *.dfm}

procedure TfrmMain.DoCreate;
begin
  // Translate the DFM texts (the Dutch source texts are the msgids) before OnCreate.
  TranslateComponent(Self);
  ShowStatus;
  inherited DoCreate;
end;

procedure TfrmMain.ShowStatus;
begin
  // Every user-visible literal in code goes through _(): Dutch source text, English from Source\Lang\en.po.
  pnlStatus.Caption := Format(_('Versie %s'), [TAppVersion.GetFileVersion]);
end;

end.

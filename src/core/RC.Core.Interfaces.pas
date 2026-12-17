unit RC.Core.Interfaces;
{ ---------------------------------------------------------------------------
  THE abstraction layer of RetroCode.

  Every module talks to every other module ONLY through the interfaces in this
  unit (plus the event topics below). Concrete classes live inside their own
  module and are never referenced from outside it, except by the composition
  root (RC.App.Bootstrap). This is what keeps the monolith modular: a module
  can be rewritten, or replaced by a test double, without touching its peers.
  --------------------------------------------------------------------------- }
{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, RC.Core.Types;

const
  { ---- Event topics ---- }
  EV_SETTINGS_CHANGED  = 'settings.changed';   { Data: TSettingChangeData }
  EV_DOC_OPENED        = 'doc.opened';         { Data: TDocumentEventData }
  EV_DOC_CLOSED        = 'doc.closed';
  EV_DOC_SAVED         = 'doc.saved';
  EV_DOC_MODIFIED      = 'doc.modified';
  EV_DOC_ACTIVATED     = 'doc.activated';
  EV_DOC_RENAMED       = 'doc.renamed';
  EV_DOC_CARET         = 'doc.caret';
  EV_DOC_EXTERNAL      = 'doc.external';       { file changed/deleted on disk behind our back }
  EV_WORKSPACE_CHANGED = 'workspace.changed';
  EV_STATUS_MESSAGE    = 'shell.status';       { Data: TStatusEventData }
  EV_APP_FOCUS_LOST    = 'app.focuslost';
  EV_APP_FOCUS_GAINED  = 'app.focusgained';
  EV_APP_SHUTDOWN      = 'app.shutdown';

  { Err text returned by IDocumentManager.Save when the disk copy changed. }
  ERR_SAVE_CONFLICT = 'conflict';

type
  { ===================== Logging ===================== }
  ILogger = interface
    ['{6B1E7C0A-2F55-4C0D-9B64-1A6D0E3F8A01}']
    procedure Log(Level: TLogLevel; const Msg: string);
    procedure Debug(const Msg: string);
    procedure Info(const Msg: string);
    procedure Warn(const Msg: string);
    procedure Error(const Msg: string);
  end;

  { ===================== Event bus ===================== }
  TEventHandler = procedure(const Topic: string; Data: TObject) of object;

  IEventBus = interface
    ['{0C2E9B4D-61AA-47B8-A3E5-5B7D1F9C2E02}']
    { Topic '*' receives everything. Returns a token for Unsubscribe. }
    function Subscribe(const Topic: string; Handler: TEventHandler): Integer;
    procedure Unsubscribe(Token: Integer);
    procedure UnsubscribeAll(Owner: TObject);
    { Data is owned by the caller and only valid during the call. }
    procedure Publish(const Topic: string; Data: TObject = nil);
  end;

  { ===================== Services ===================== }
  IServiceRegistry = interface
    ['{3D8F5A12-9C7E-4B21-8E60-7A4C2B1D9F03}']
    procedure Provide(const IID: TGUID; const Service: IInterface);
    function TryGet(const IID: TGUID; out Service: IInterface): Boolean;
    { Raises EServiceNotFound when nobody provides IID. }
    function Need(const IID: TGUID): IInterface;
  end;

  { ===================== File system ===================== }
  TDirEntry = record
    Name: string;
    IsDir: Boolean;
  end;
  TDirEntries = array of TDirEntry;

  IFileSystem = interface
    ['{A7B3C9D1-4E26-4F8A-B015-9C6E2D7A3B04}']
    { All raise EFileSystemError with a human readable message. }
    function ReadAllBytes(const Path: string): TBytes;
    procedure WriteAllBytesAtomic(const Path: string; const Data: TBytes);
    function FileExists(const Path: string): Boolean;
    function DirectoryExists(const Path: string): Boolean;
    function GetStamp(const Path: string): TFileStamp;
    function ListDirectory(const Dir: string): TDirEntries;  { unsorted, no '.' / '..' }
    function ConfigDir: string;                              { created on demand }
    function EnsureDirectory(const Dir: string): Boolean;
    function DeleteFile(const Path: string): Boolean;
  end;

  { ===================== Settings ===================== }
  TSettingKind = (skBool, skInt, skString, skEnum, skFont);

  TSettingDef = record
    Key: string;        { e.g. 'editor.tabSize' }
    Category: string;   { e.g. 'Editor' or 'Editor/Display' }
    Title: string;
    Hint: string;
    Kind: TSettingKind;
    Default: string;    { textual default: 'true', '4', 'Courier New' ... }
    MinVal, MaxVal: Integer;
    Choices: string;    { skEnum: comma separated }
    Hidden: Boolean;    { internal state: not shown in the settings dialog }
  end;

  TSettingChangeData = class(TObject)
  public
    Key: string;
  end;

  ISettings = interface
    ['{E5A1D7F3-8B42-4C96-A0D3-2F7B9E6C1A05}']
    procedure Define(const Def: TSettingDef);
    function DefinitionCount: Integer;
    function DefinitionAt(Index: Integer): TSettingDef;
    function FindDefinition(const Key: string; out Def: TSettingDef): Boolean;

    function GetBool(const Key: string): Boolean;
    function GetInt(const Key: string): Integer;
    function GetStr(const Key: string): string;
    procedure SetBool(const Key: string; Value: Boolean);
    procedure SetInt(const Key: string; Value: Integer);
    procedure SetStr(const Key: string; const Value: string);

    function IsDefault(const Key: string): Boolean;
    procedure ResetToDefault(const Key: string);
    procedure Save;
  end;

  { ===================== Commands ===================== }
  TCommandProc = procedure of object;
  TCommandEnabledFn = function: Boolean of object;

  TCommandInfo = record
    Id, Title, Category, Shortcut: string;
  end;

  ICommandRegistry = interface
    ['{F2C8B6E4-7A19-4D35-9E81-3B5D0A7F4C06}']
    procedure Add(const Id, Title, Category, Shortcut: string;
      Run: TCommandProc; Enabled: TCommandEnabledFn = nil);
    function Execute(const Id: string): Boolean;       { False if unknown/disabled }
    function IsEnabled(const Id: string): Boolean;
    function Count: Integer;
    function InfoAt(Index: Integer): TCommandInfo;
    function Find(const Id: string; out Info: TCommandInfo): Boolean;
  end;

  { ===================== Documents ===================== }
  IDocument = interface
    ['{19D4E6A8-3C70-4F52-8B9A-6E1C7D2A5B07}']
    function GetId: string;
    function GetFilePath: string;
    procedure SetFilePath(const Value: string);
    function GetTitle: string;
    function GetModified: Boolean;
    procedure SetModified(Value: Boolean);
    function GetEol: TEolStyle;
    procedure SetEol(Value: TEolStyle);
    function GetEncoding: TTextEncoding;
    procedure SetEncoding(Value: TTextEncoding);
    function GetFinalNewline: Boolean;
    procedure SetFinalNewline(Value: Boolean);
    function GetLanguageId: string;
    procedure SetLanguageId(const Value: string);
    function GetStamp: TFileStamp;
    procedure SetStamp(const Value: TFileStamp);
    function GetLastEditTick: QWord;
    function GetLines: TStrings;
    function GetView: TComponent;   { in practice a TWinControl; core stays LCL-free }
    function GetCaretLine: Integer;   { 1-based }
    function GetCaretCol: Integer;    { 1-based }
    function GetReadOnly: Boolean;
    procedure SetReadOnly(Value: Boolean);

    { Replaces the whole buffer, clears undo history and the modified flag. }
    procedure ResetContent(const Text: string);
    procedure GotoLine(Line, Col: Integer);
    procedure FocusView;
    procedure TrimTrailingWhitespace;
    { Frees the UI resources immediately. The document is unusable afterwards. }
    procedure Dispose;

    property Id: string read GetId;
    property FilePath: string read GetFilePath write SetFilePath;   { '' = untitled }
    property Title: string read GetTitle;
    property Modified: Boolean read GetModified write SetModified;
    property Eol: TEolStyle read GetEol write SetEol;
    property Encoding: TTextEncoding read GetEncoding write SetEncoding;
    property FinalNewline: Boolean read GetFinalNewline write SetFinalNewline;
    property LanguageId: string read GetLanguageId write SetLanguageId;
    property DiskStamp: TFileStamp read GetStamp write SetStamp;
    property LastEditTick: QWord read GetLastEditTick;
    property Lines: TStrings read GetLines;
    property View: TComponent read GetView;
    property CaretLine: Integer read GetCaretLine;
    property CaretCol: Integer read GetCaretCol;
    property ReadOnly: Boolean read GetReadOnly write SetReadOnly;
  end;

  { Implemented by the editor module; consumed by the documents module. }
  IDocumentFactory = interface
    ['{4A7E1C93-B6D2-4E08-A5F9-8D3B0C6E2A08}']
    function CreateDocument(const UntitledNumber: Integer): IDocument;
    function LanguageForFile(const FileName: string): string;
    function LanguageName(const LanguageId: string): string;
    { Fills Strings with 'Display Name=languageId' pairs. }
    procedure ListLanguages(Strings: TStrings);
  end;

  TDocumentEventData = class(TObject)
  public
    Doc: IDocument;
  end;

  IDocumentManager = interface
    ['{8C5B2F70-D1A3-4964-9E7B-0A6F3D8C1B09}']
    function NewDocument: IDocument;
    { Re-uses the tab if the file is already open. }
    function OpenFile(const Path: string; out Doc: IDocument; out Err: string): Boolean;
    function Save(const Doc: IDocument; out Err: string): Boolean;
    { Like Save, but overwrites even when the file changed on disk. }
    function SaveForced(const Doc: IDocument; out Err: string): Boolean;
    { For auto save: never trims whitespace or adds a final newline. }
    function SaveQuiet(const Doc: IDocument; out Err: string): Boolean;
    function SaveAs(const Doc: IDocument; const Path: string; out Err: string): Boolean;
    function Reload(const Doc: IDocument; out Err: string): Boolean;
    { No prompting here: the UI decides first. }
    procedure Close(const Doc: IDocument);
    function Count: Integer;
    function Items(Index: Integer): IDocument;
    function IndexOf(const Doc: IDocument): Integer;
    function FindByPath(const Path: string): IDocument;
    function GetActive: IDocument;
    procedure SetActive(const Doc: IDocument);
    function DirtyCount: Integer;
    { Recovery snapshots of unsaved work (hot exit). }
    procedure FlushRecovery;
    function RestoreRecovered: Integer;          { returns number of docs restored }
    procedure DiscardRecovery(const Doc: IDocument);
    { Records the current on-disk state as "seen" (user chose to keep own version). }
    procedure AcknowledgeDiskState(const Doc: IDocument);
    { Application exit: dispose every document but KEEP recovery snapshots. }
    procedure ShutdownKeepRecovery;
    { Detects files changed/deleted behind our back. }
    procedure CheckExternalChanges;
    property Active: IDocument read GetActive write SetActive;
  end;

  { UI flows around documents (dialogs, confirmations). Used by the shell. }
  IDocumentActions = interface
    ['{2B6F8D31-A5C4-4E79-8D02-9A1E7C3B5F10}']
    { Asks to save when needed. True if the document may be closed (and was closed). }
    function CloseDocument(const Doc: IDocument): Boolean;
    function CloseAllDocuments: Boolean;
    procedure OpenPaths(Paths: TStrings);
    { Called when the window is closing. False = user cancelled. }
    function PrepareShutdown: Boolean;
  end;

  { ===================== Workspace ===================== }
  IWorkspace = interface
    ['{B9D3A5E7-2C84-4F16-8A0B-5E7C1D9F3A0A}']
    function GetRoot: string;
    procedure OpenFolder(const Path: string);
    procedure CloseFolder;
    { Walks the workspace honouring 'search.excludeDirs'. Max protects memory. }
    procedure CollectFiles(Files: TStrings; MaxFiles: Integer);
    function RelativePath(const FullPath: string): string;
    property Root: string read GetRoot;
  end;

  { ===================== Terminal ===================== }
  ITerminalService = interface
    ['{C4E8F1A6-5D39-4B72-9A0C-7F2D6B8E1A0B}']
    function IsVisible: Boolean;
    function IsDetached: Boolean;
    procedure Show;
    procedure Hide;
    procedure Toggle;
    procedure Detach;
    procedure Attach;
    procedure NewSession;
    procedure SendLine(const CommandLine: string);
    { The shell hands over the panel in which the terminal docks (a TWinControl). }
    procedure SetDockHost(Host: TComponent);
    procedure PersistState;
  end;

  { ===================== UI contributions ===================== }
  { Modules own their widgets; the shell only decides where they are placed.
    Returned components are TWinControl descendants. }
  IEditorUI = interface
    ['{5E2A9C41-7B38-4D60-A1F7-3C8E0D5B9A0E}']
    function CreateFindBar(AParent: TComponent): TComponent;
    function IsFindBarVisible: Boolean;
  end;

  IWorkspaceUI = interface
    ['{7A4C1E95-2D63-4B08-9F3A-6E0B8D2C5A0F}']
    function CreateExplorer(AParent: TComponent): TComponent;
    function IsExplorerVisible: Boolean;
  end;

  { ===================== Shell (main window) ===================== }
  TStatusEventData = class(TObject)
  public
    Text: string;
  end;

  { ===================== Modules ===================== }
  IAppContext = interface
    ['{D1F7A3C5-8E60-4A94-B2D8-4C9E0B6A7F0C}']
    function GetServices: IServiceRegistry;
    function GetEvents: IEventBus;
    function GetCommands: ICommandRegistry;
    function GetLog: ILogger;
    function GetFileSystem: IFileSystem;
    function GetSettings: ISettings;      { resolved lazily; settings module provides it }
    property Services: IServiceRegistry read GetServices;
    property Events: IEventBus read GetEvents;
    property Commands: ICommandRegistry read GetCommands;
    property Log: ILogger read GetLog;
    property FileSystem: IFileSystem read GetFileSystem;
    property Settings: ISettings read GetSettings;
  end;

  IModule = interface
    ['{E6A2B8D4-9F51-4C07-A3E9-1D5B7C0F8A0D}']
    function Name: string;
    function Dependencies: string;                   { comma separated module names }
    procedure Initialize(const Ctx: IAppContext);    { register services, settings, commands }
    procedure Start;                                 { all dependencies are initialised }
    procedure Stop;
  end;

implementation

end.

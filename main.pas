// src/main.pas
program SystemIntegrityMonitor;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}{$IFDEF UseCThreads}
  cthreads,
  {$ENDIF}{$ENDIF}
  Classes, SysUtils, BaseUnix, Unix, DateUtils, MD5, SHA1, Process, IniFiles;

const
  CONFIG_FILE = 'config/simonitor.ini';
  LOG_FILE = 'logs/monitor.log';
  DATA_DIR = 'data/';
  VERSION = '1.0.0';

type
  TFileInfo = record
    FileName: string;
    Size: Int64;
    Modified: TDateTime;
    Hash: string;
  end;

  TFileList = array of TFileInfo;

var
  Config: TIniFile;
  FileList: TFileList;

// Initialize configuration
procedure InitConfig;
begin
  if not DirectoryExists('config') then
    MkDir('config');
  if not DirectoryExists('logs') then
    MkDir('logs');
  if not DirectoryExists('data') then
    MkDir('data');

  Config := TIniFile.Create(CONFIG_FILE);
  
  // Set default values if they don't exist
  if not Config.SectionExists('General') then
  begin
    Config.WriteString('General', 'Version', VERSION);
    Config.WriteString('General', 'LogLevel', 'INFO');
    Config.WriteInteger('General', 'ScanInterval', 300); // 5 minutes
    Config.WriteString('General', 'MonitoredDirs', '/etc,/var/log');
  end;

  if not Config.SectionExists('Alerts') then
  begin
    Config.WriteString('Alerts', 'Email', '');
    Config.WriteString('Alerts', 'SMTP_Server', '');
    Config.WriteInteger('SMTP_Port', 25);
    Config.WriteString('Alerts', 'SMTP_User', '');
    Config.WriteString('Alerts', 'SMTP_Pass', '');
  end;

  Config.UpdateFile;
end;

// Log messages to file and console
procedure Log(const Msg: string; Level: string = 'INFO');
var
  LogMsg: string;
  LogFile: TextFile;
begin
  LogMsg := Format('[%s] [%s] %s', [FormatDateTime('yyyy-mm-dd hh:nn:ss', Now), Level, Msg]);
  
  // Write to console
  if Level = 'ERROR' then
    WriteLn(ErrOutput, LogMsg)
  else
    WriteLn(LogMsg);
  
  // Write to log file
  try
    AssignFile(LogFile, LOG_FILE);
    if FileExists(LOG_FILE) then
      Append(LogFile)
    else
      Rewrite(LogFile);
    
    WriteLn(LogFile, LogMsg);
    CloseFile(LogFile);
  except
    on E: Exception do
      WriteLn(ErrOutput, 'Error writing to log file: ', E.Message);
  end;
end;

// Get file hash using MD5
function GetFileHash(const FileName: string): string;
var
  Hash: TMD5Digest;
  F: File;
  Buffer: array[0..8191] of Byte;
  BytesRead: Integer;
  Context: TMD5Context;
begin
  Result := '';
  if not FileExists(FileName) then
    Exit;
    
  try
    AssignFile(F, FileName);
    FileMode := fmOpenRead or fmShareDenyNone;
    Reset(F, 1);
    
    MD5Init(Context);
    repeat
      BlockRead(F, Buffer, SizeOf(Buffer), BytesRead);
      if BytesRead > 0 then
        MD5Update(Context, Buffer, BytesRead);
    until BytesRead = 0;
    CloseFile(F);
    
    Hash := MD5Final(Context);
    Result := MD5Print(Hash);
  except
    on E: Exception do
      Log('Error calculating hash for ' + FileName + ': ' + E.Message, 'ERROR');
  end;
end;

// Scan a directory and return file list
procedure ScanDirectory(const Path: string; var FileList: TFileList);
var
  SearchRec: TSearchRec;
  FileInfo: TFileInfo;
  FilePath: string;
begin
  if FindFirst(IncludeTrailingPathDelimiter(Path) + '*', faAnyFile, SearchRec) = 0 then
  begin
    repeat
      if (SearchRec.Name = '.') or (SearchRec.Name = '..') then
        Continue;
        
      FilePath := IncludeTrailingPathDelimiter(Path) + SearchRec.Name;
      
      if (SearchRec.Attr and faDirectory) = faDirectory then
      begin
        // Recursively scan subdirectories
        ScanDirectory(FilePath, FileList);
      end
      else
      begin
        // Add file to list
        FileInfo.FileName := FilePath;
        FileInfo.Size := SearchRec.Size;
        FileInfo.Modified := FileDateToDateTime(SearchRec.Time);
        FileInfo.Hash := GetFileHash(FilePath);
        
        SetLength(FileList, Length(FileList) + 1);
        FileList[High(FileList)] := FileInfo;
      end;
    until FindNext(SearchRec) <> 0;
    FindClose(SearchRec);
  end;
end;

// Save file list to disk
procedure SaveFileList(const FileList: TFileList; const FileName: string);
var
  F: TextFile;
  i: Integer;
begin
  try
    AssignFile(F, FileName);
    Rewrite(F);
    
    for i := 0 to High(FileList) do
    begin
      WriteLn(F, FileList[i].FileName);
      WriteLn(F, FileList[i].Size);
      WriteLn(F, DateTimeToStr(FileList[i].Modified));
      WriteLn(F, FileList[i].Hash);
      WriteLn(F, '---');
    end;
    
    CloseFile(F);
  except
    on E: Exception do
      Log('Error saving file list: ' + E.Message, 'ERROR');
  end;
end;

// Load file list from disk
function LoadFileList(const FileName: string): TFileList;
var
  F: TextFile;
  Line: string;
  FileInfo: TFileInfo;
  LineCount: Integer;
begin
  SetLength(Result, 0);
  
  if not FileExists(FileName) then
    Exit;
    
  try
    AssignFile(F, FileName);
    Reset(F);
    
    LineCount := 0;
    while not Eof(F) do
    begin
      // Read file name
      ReadLn(F, FileInfo.FileName);
      if FileInfo.FileName = '---' then
        Continue;
        
      // Read size
      ReadLn(F, Line);
      FileInfo.Size := StrToInt64Def(Line, 0);
      
      // Read modified date
      ReadLn(F, Line);
      FileInfo.Modified := StrToDateTimeDef(Line, 0);
      
      // Read hash
      ReadLn(F, FileInfo.Hash);
      
      // Skip separator
      if not Eof(F) then
        ReadLn(F, Line);
        
      // Add to result
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := FileInfo;
      
      Inc(LineCount);
      if (LineCount mod 100) = 0 then
        Write('.');
    end;
    
    CloseFile(F);
    WriteLn;
  except
    on E: Exception do
      Log('Error loading file list: ' + E.Message, 'ERROR');
  end;
end;

// Compare two file lists and report differences
procedure CompareFileLists(const OldList, NewList: TFileList);
var
  i, j: Integer;
  Found: Boolean;
begin
  // Check for modified or deleted files
  for i := 0 to High(OldList) do
  begin
    Found := False;
    for j := 0 to High(NewList) do
    begin
      if OldList[i].FileName = NewList[j].FileName then
      begin
        Found := True;
        if (OldList[i].Size <> NewList[j].Size) or 
           (OldList[i].Modified <> NewList[j].Modified) or
           (OldList[i].Hash <> NewList[j].Hash) then
        begin
          Log(Format('File modified: %s', [OldList[i].FileName]), 'WARNING');
          // Additional checks can be added here
        end;
        Break;
      end;
    end;
    
    if not Found then
      Log(Format('File deleted: %s', [OldList[i].FileName]), 'WARNING');
  end;
  
  // Check for new files
  for i := 0 to High(NewList) do
  begin
    Found := False;
    for j := 0 to High(OldList) do
    begin
      if NewList[i].FileName = OldList[j].FileName then
      begin
        Found := True;
        Break;
      end;
    end;
    
    if not Found then
      Log(Format('New file: %s', [NewList[i].FileName]), 'INFO');
  end;
end;

// Main monitoring procedure
procedure Monitor;
var
  OldFileList, NewFileList: TFileList;
  Dirs: TStringList;
  i: Integer;
  BaselineFile: string;
begin
  Log('Starting System Integrity Monitor v' + VERSION);
  
  // Initialize configuration
  InitConfig;
  
  // Get monitored directories
  Dirs := TStringList.Create;
  try
    Dirs.CommaText := Config.ReadString('General', 'MonitoredDirs', '');
    if Dirs.Count = 0 then
    begin
      Log('No directories to monitor. Please configure MonitoredDirs in the config file.', 'ERROR');
      Exit;
    end;
    
    Log('Monitoring directories: ' + Dirs.CommaText);
    
    // Load or create baseline
    BaselineFile := DATA_DIR + 'baseline.dat';
    if FileExists(BaselineFile) then
    begin
      Log('Loading baseline from ' + BaselineFile);
      OldFileList := LoadFileList(BaselineFile);
      Log(Format('Loaded %d files from baseline', [Length(OldFileList)]));
    end
    else
    begin
      Log('No baseline found. Creating initial scan...');
      SetLength(OldFileList, 0);
      for i := 0 to Dirs.Count - 1 do
        ScanDirectory(Dirs[i], OldFileList);
      SaveFileList(OldFileList, BaselineFile);
      Log(Format('Created baseline with %d files', [Length(OldFileList)]));
      Exit;
    end;
    
    // Main monitoring loop
    Log('Starting monitoring. Press Ctrl+C to stop.');
    while True do
    begin
      // Scan all monitored directories
      SetLength(NewFileList, 0);
      for i := 0 to Dirs.Count - 1 do
      begin
        Log('Scanning directory: ' + Dirs[i]);
        ScanDirectory(Dirs[i], NewFileList);
      end;
      
      // Compare with baseline
      Log(Format('Found %d files. Comparing with baseline...', [Length(NewFileList)]));
      CompareFileLists(OldFileList, NewFileList);
      
      // Update baseline
      OldFileList := Copy(NewFileList, 0, Length(NewFileList));
      SaveFileList(OldFileList, BaselineFile);
      
      // Wait for next scan
      Sleep(Config.ReadInteger('General', 'ScanInterval', 300) * 1000);
    end;
    
  finally
    Dirs.Free;
    Config.Free;
  end;
end;

begin
  try
    Monitor;
  except
    on E: Exception do
    begin
      Log('Fatal error: ' + E.Message, 'ERROR');
      ExitCode := 1;
    end;
  end;
end.
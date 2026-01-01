unit configmanager;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, yamlparser;

type
  TLogLevel = (llDebug, llInfo, llWarning, llError, llFatal);
  
  TMonitorProfile = record
    Name: string;
    Enabled: Boolean;
    Paths: TStringArray;
    ExcludePatterns: TStringArray;
    ScanInterval: Integer; // in seconds
    CheckFileSize: Boolean;
    CheckModifiedTime: Boolean;
    CheckPermissions: Boolean;
    CheckContentHash: Boolean;
    HashAlgorithm: string; // 'md5', 'sha1', 'sha256'
  end;
  
  TAlertConfig = record
    Enabled: Boolean;
    Email: string;
    SMTP_Server: string;
    SMTP_Port: Integer;
    SMTP_User: string;
    SMTP_Password: string;
    SMTP_UseTLS: Boolean;
    SlackWebhookURL: string;
    WebhookURL: string;
    MinSeverity: TLogLevel;
  end;
  
  TDatabaseConfig = record
    Type_: string; // 'sqlite', 'postgresql', 'mysql'
    Host: string;
    Port: Integer;
    Database: string;
    Username: string;
    Password: string;
    Filename: string; // for SQLite
  end;
  
  TServerConfig = record
    Host: string;
    Port: Integer;
    UseSSL: Boolean;
    SSLCertFile: string;
    SSLKeyFile: string;
    APIToken: string;
    RateLimit: Integer; // requests per minute
  end;
  
  TConfigManager = class
  private
    FConfigFile: string;
    FConfig: TYamlValue;
    FProfiles: array of TMonitorProfile;
    FAlertConfig: TAlertConfig;
    FDatabaseConfig: TDatabaseConfig;
    FServerConfig: TServerConfig;
    
    function GetLogLevel(const Level: string): TLogLevel;
    function LoadProfile(ProfileNode: TYamlValue): TMonitorProfile;
    function LoadAlertConfig(ConfigNode: TYamlValue): TAlertConfig;
    function LoadDatabaseConfig(ConfigNode: TYamlValue): TDatabaseConfig;
    function LoadServerConfig(ConfigNode: TYamlValue): TServerConfig;
  public
    constructor Create(const ConfigFile: string);
    destructor Destroy; override;
    
    procedure LoadConfig;
    procedure SaveConfig;
    function ValidateConfig: Boolean;
    
    // Getters
    function GetProfile(const Name: string): TMonitorProfile;
    function GetProfiles: TStringArray;
    function GetAlertConfig: TAlertConfig;
    function GetDatabaseConfig: TDatabaseConfig;
    function GetServerConfig: TServerConfig;
    
    // Setters
    procedure UpdateProfile(const Profile: TMonitorProfile);
    procedure UpdateAlertConfig(const Config: TAlertConfig);
    procedure UpdateDatabaseConfig(const Config: TDatabaseConfig);
    procedure UpdateServerConfig(const Config: TServerConfig);
  end;

implementation

{ TConfigManager }

constructor TConfigManager.Create(const ConfigFile: string);
begin
  FConfigFile := ConfigFile;
  FConfig := nil;
  SetLength(FProfiles, 0);
  
  // Initialize default values
  with FAlertConfig do
  begin
    Enabled := False;
    Email := '';
    SMTP_Server := '';
    SMTP_Port := 25;
    SMTP_User := '';
    SMTP_Password := '';
    SMTP_UseTLS := False;
    SlackWebhookURL := '';
    WebhookURL := '';
    MinSeverity := llWarning;
  end;
  
  with FDatabaseConfig do
  begin
    Type_ := 'sqlite';
    Host := 'localhost';
    Port := 0;
    Database := '';
    Username := '';
    Password := '';
    Filename := 'simonitor.db';
  end;
  
  with FServerConfig do
  begin
    Host := '0.0.0.0';
    Port := 8080;
    UseSSL := False;
    SSLCertFile := '';
    SSLKeyFile := '';
    APIToken := '';
    RateLimit := 60; // 60 requests per minute
  end;
end;

destructor TConfigManager.Destroy;
begin
  if Assigned(FConfig) then
    FConfig.Free;
  inherited Destroy;
end;

function TConfigManager.GetLogLevel(const Level: string): TLogLevel;
var
  LowerLevel: string;
begin
  LowerLevel := LowerCase(Level);
  if LowerLevel = 'debug' then
    Result := llDebug
  else if LowerLevel = 'info' then
    Result := llInfo
  else if (LowerLevel = 'warn') or (LowerLevel = 'warning') then
    Result := llWarning
  else if LowerLevel = 'error' then
    Result := llError
  else if LowerLevel = 'fatal' then
    Result := llFatal
  else
    Result := llInfo; // Default to Info
end;

function TConfigManager.LoadProfile(ProfileNode: TYamlValue): TMonitorProfile;
var
  I: Integer;
  PathsNode, ExcludeNode: TYamlValue;
begin
  Result.Name := ProfileNode.Values['name'].AsString;
  Result.Enabled := ProfileNode.Values['enabled'].AsBoolean(True);
  
  // Load paths
  PathsNode := ProfileNode.Values['paths'];
  if Assigned(PathsNode) and PathsNode.IsList then
  begin
    SetLength(Result.Paths, PathsNode.Count);
    for I := 0 to PathsNode.Count - 1 do
      Result.Paths[I] := PathsNode[I].AsString;
  end;
  
  // Load exclude patterns
  ExcludeNode := ProfileNode.Values['exclude'];
  if Assigned(ExcludeNode) and ExcludeNode.IsList then
  begin
    SetLength(Result.ExcludePatterns, ExcludeNode.Count);
    for I := 0 to ExcludeNode.Count - 1 do
      Result.ExcludePatterns[I] := ExcludeNode[I].AsString;
  end;
  
  // Load scan settings
  Result.ScanInterval := ProfileNode.Values['scan_interval'].AsInteger(300); // Default 5 minutes
  Result.CheckFileSize := ProfileNode.Values['check_size'].AsBoolean(True);
  Result.CheckModifiedTime := ProfileNode.Values['check_mtime'].AsBoolean(True);
  Result.CheckPermissions := ProfileNode.Values['check_perms'].AsBoolean(True);
  Result.CheckContentHash := ProfileNode.Values['check_hash'].AsBoolean(True);
  Result.HashAlgorithm := LowerCase(ProfileNode.Values['hash_algorithm'].AsString('sha256'));
  
  // Validate hash algorithm
  if (Result.HashAlgorithm <> 'md5') and 
     (Result.HashAlgorithm <> 'sha1') and 
     (Result.HashAlgorithm <> 'sha256') then
    Result.HashAlgorithm := 'sha256'; // Default to SHA-256
end;

function TConfigManager.LoadAlertConfig(ConfigNode: TYamlValue): TAlertConfig;
begin
  with Result do
  begin
    Enabled := ConfigNode.Values['enabled'].AsBoolean(False);
    Email := ConfigNode.Values['email'].AsString('');
    SMTP_Server := ConfigNode.Values['smtp_server'].AsString('');
    SMTP_Port := ConfigNode.Values['smtp_port'].AsInteger(25);
    SMTP_User := ConfigNode.Values['smtp_user'].AsString('');
    SMTP_Password := ConfigNode.Values['smtp_password'].AsString('');
    SMTP_UseTLS := ConfigNode.Values['smtp_use_tls'].AsBoolean(False);
    SlackWebhookURL := ConfigNode.Values['slack_webhook'].AsString('');
    WebhookURL := ConfigNode.Values['webhook_url'].AsString('');
    MinSeverity := GetLogLevel(ConfigNode.Values['min_severity'].AsString('warning'));
  end;
end;

function TConfigManager.LoadDatabaseConfig(ConfigNode: TYamlValue): TDatabaseConfig;
begin
  with Result do
  begin
    Type_ := LowerCase(ConfigNode.Values['type'].AsString('sqlite'));
    Host := ConfigNode.Values['host'].AsString('localhost');
    Port := ConfigNode.Values['port'].AsInteger(0);
    Database := ConfigNode.Values['database'].AsString('');
    Username := ConfigNode.Values['username'].AsString('');
    Password := ConfigNode.Values['password'].AsString('');
    Filename := ConfigNode.Values['filename'].AsString('simonitor.db');
    
    // Set default ports based on database type
    if (Port = 0) then
    begin
      if Type_ = 'postgresql' then
        Port := 5432
      else if Type_ = 'mysql' then
        Port := 3306;
    end;
  end;
end;

function TConfigManager.LoadServerConfig(ConfigNode: TYamlValue): TServerConfig;
begin
  with Result do
  begin
    Host := ConfigNode.Values['host'].AsString('0.0.0.0');
    Port := ConfigNode.Values['port'].AsInteger(8080);
    UseSSL := ConfigNode.Values['use_ssl'].AsBoolean(False);
    SSLCertFile := ConfigNode.Values['ssl_cert_file'].AsString('');
    SSLKeyFile := ConfigNode.Values['ssl_key_file'].AsString('');
    APIToken := ConfigNode.Values['api_token'].AsString('');
    RateLimit := ConfigNode.Values['rate_limit'].AsInteger(60); // requests per minute
  end;
end;

procedure TConfigManager.LoadConfig;
var
  Parser: TYamlParser;
  RootNode, ProfilesNode, ProfileNode: TYamlValue;
  I: Integer;
begin
  if not FileExists(FConfigFile) then
    raise Exception.CreateFmt('Configuration file not found: %s', [FConfigFile]);
  
  Parser := TYamlParser.Create;
  try
    try
      // Parse the YAML file
      RootNode := Parser.ParseFromFile(FConfigFile);
      
      // Load server configuration
      if RootNode.HasKey('server') then
        FServerConfig := LoadServerConfig(RootNode.Values['server']);
      
      // Load database configuration
      if RootNode.HasKey('database') then
        FDatabaseConfig := LoadDatabaseConfig(RootNode.Values['database']);
      
      // Load alert configuration
      if RootNode.HasKey('alerts') then
        FAlertConfig := LoadAlertConfig(RootNode.Values['alerts']);
      
      // Load monitoring profiles
      if RootNode.HasKey('profiles') then
      begin
        ProfilesNode := RootNode.Values['profiles'];
        if ProfilesNode.IsList then
        begin
          SetLength(FProfiles, ProfilesNode.Count);
          for I := 0 to ProfilesNode.Count - 1 do
          begin
            ProfileNode := ProfilesNode[I];
            if ProfileNode.IsMap then
              FProfiles[I] := LoadProfile(ProfileNode);
          end;
        end;
      end;
      
      // Store the parsed config
      if Assigned(FConfig) then
        FConfig.Free;
      FConfig := RootNode;
      RootNode := nil; // Prevent double-free
      
    except
      on E: Exception do
        raise Exception.CreateFmt('Error loading configuration: %s', [E.Message]);
    end;
  finally
    Parser.Free;
    if Assigned(RootNode) then
      RootNode.Free;
  end;
end;

procedure TConfigManager.SaveConfig;
begin
  // Implementation for saving configuration back to YAML
  // This is a placeholder - actual implementation would convert the internal
  // structures back to YAML format and save to file
  raise Exception.Create('SaveConfig not yet implemented');
end;

function TConfigManager.ValidateConfig: Boolean;
var
  I: Integer;
begin
  Result := False;
  
  // Check if we have at least one profile
  if Length(FProfiles) = 0 then
    raise Exception.Create('No monitoring profiles defined');
  
  // Validate each profile
  for I := 0 to High(FProfiles) do
  begin
    if Length(FProfiles[I].Paths) = 0 then
      raise Exception.CreateFmt('Profile "%s" has no paths defined', [FProfiles[I].Name]);
    
    // Validate hash algorithm
    if FProfiles[I].CheckContentHash and 
       (FProfiles[I].HashAlgorithm <> 'md5') and 
       (FProfiles[I].HashAlgorithm <> 'sha1') and 
       (FProfiles[I].HashAlgorithm <> 'sha256') then
      raise Exception.CreateFmt('Invalid hash algorithm "%s" in profile "%s"', 
        [FProfiles[I].HashAlgorithm, FProfiles[I].Name]);
  end;
  
  // Validate server configuration
  if (FServerConfig.Port <= 0) or (FServerConfig.Port > 65535) then
    raise Exception.CreateFmt('Invalid server port: %d', [FServerConfig.Port]);
    
  if FServerConfig.UseSSL then
  begin
    if not FileExists(FServerConfig.SSLCertFile) then
      raise Exception.CreateFmt('SSL certificate file not found: %s', [FServerConfig.SSLCertFile]);
    if not FileExists(FServerConfig.SSLKeyFile) then
      raise Exception.CreateFmt('SSL key file not found: %s', [FServerConfig.SSLKeyFile]);
  end;
  
  // Validate database configuration
  if FDatabaseConfig.Type_ = 'sqlite' then
  begin
    if Trim(FDatabaseConfig.Filename) = '' then
      raise Exception.Create('SQLite database filename cannot be empty');
  end
  else if (FDatabaseConfig.Type_ = 'postgresql') or (FDatabaseConfig.Type_ = 'mysql') then
  begin
    if Trim(FDatabaseConfig.Host) = '' then
      raise Exception.Create('Database host cannot be empty');
    if (FDatabaseConfig.Port <= 0) or (FDatabaseConfig.Port > 65535) then
      raise Exception.CreateFmt('Invalid database port: %d', [FDatabaseConfig.Port]);
    if Trim(FDatabaseConfig.Database) = '' then
      raise Exception.Create('Database name cannot be empty');
  end
  else
  begin
    raise Exception.CreateFmt('Unsupported database type: %s', [FDatabaseConfig.Type_]);
  end;
  
  Result := True;
end;

function TConfigManager.GetProfile(const Name: string): TMonitorProfile;
var
  I: Integer;
begin
  for I := 0 to High(FProfiles) do
  begin
    if SameText(FProfiles[I].Name, Name) then
    begin
      Result := FProfiles[I];
      Exit;
    end;
  end;
  raise Exception.CreateFmt('Profile not found: %s', [Name]);
end;

function TConfigManager.GetProfiles: TStringArray;
var
  I: Integer;
begin
  SetLength(Result, Length(FProfiles));
  for I := 0 to High(FProfiles) do
    Result[I] := FProfiles[I].Name;
end;

function TConfigManager.GetAlertConfig: TAlertConfig;
begin
  Result := FAlertConfig;
end;

function TConfigManager.GetDatabaseConfig: TDatabaseConfig;
begin
  Result := FDatabaseConfig;
end;

function TConfigManager.GetServerConfig: TServerConfig;
begin
  Result := FServerConfig;
end;

procedure TConfigManager.UpdateProfile(const Profile: TMonitorProfile);
var
  I: Integer;
  Found: Boolean;
begin
  Found := False;
  for I := 0 to High(FProfiles) do
  begin
    if SameText(FProfiles[I].Name, Profile.Name) then
    begin
      FProfiles[I] := Profile;
      Found := True;
      Break;
    end;
  end;
  
  if not Found then
  begin
    SetLength(FProfiles, Length(FProfiles) + 1);
    FProfiles[High(FProfiles)] := Profile;
  end;
  
  // Save the updated configuration
  SaveConfig;
end;

procedure TConfigManager.UpdateAlertConfig(const Config: TAlertConfig);
begin
  FAlertConfig := Config;
  SaveConfig;
end;

procedure TConfigManager.UpdateDatabaseConfig(const Config: TDatabaseConfig);
begin
  FDatabaseConfig := Config;
  SaveConfig;
end;

procedure TConfigManager.UpdateServerConfig(const Config: TServerConfig);
begin
  FServerConfig := Config;
  SaveConfig;
end;

end.

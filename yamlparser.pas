unit yamlparser;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Contnrs;

type
  TYamlValueType = (yvtString, yvtInteger, yvtFloat, yvtBoolean, yvtList, yvtMap, yvtNull);
  
  TYamlValue = class
  private
    FValueType: TYamlValueType;
    FStringValue: string;
    FIntValue: Int64;
    FFloatValue: Double;
    FBoolValue: Boolean;
    FList: TObjectList;
    FMap: TStringList;
    function GetCount: Integer;
    function GetItem(Index: Integer): TYamlValue;
    function GetKey(Index: Integer): string;
    function GetValue(const Key: string): TYamlValue;
  public
    constructor Create;
    destructor Destroy; override;
    
    // Type checking
    function IsString: Boolean;
    function IsInteger: Boolean;
    function IsFloat: Boolean;
    function IsBoolean: Boolean;
    function IsList: Boolean;
    function IsMap: Boolean;
    function IsNull: Boolean;
    
    // Value getters
    function AsString(const Default: string = ''): string;
    function AsInteger(Default: Int64 = 0): Int64;
    function AsFloat(Default: Double = 0.0): Double;
    function AsBoolean(Default: Boolean = False): Boolean;
    
    // List operations
    procedure Add(Value: TYamlValue);
    procedure Delete(Index: Integer);
    procedure Clear;
    
    // Map operations
    procedure Put(const Key: string; Value: TYamlValue);
    function HasKey(const Key: string): Boolean;
    procedure Remove(const Key: string);
    
    // Properties
    property Count: Integer read GetCount;
    property Items[Index: Integer]: TYamlValue read GetItem; default;
    property Keys[Index: Integer]: string read GetKey;
    property Values[const Key: string]: TYamlValue read GetValue; default;
    property ValueType: TYamlValueType read FValueType;
  end;

  TYamlParser = class
  private
    FCurrentLine: Integer;
    FLines: TStringList;
    
    function ParseValue(const Line: string; var Key: string; var Value: string; var Indent: Integer): Boolean;
    function ParseScalar(const Value: string): TYamlValue;
    function ParseList(Indent: Integer): TYamlValue;
    function ParseMap(Indent: Integer): TYamlValue;
    function GetIndent(const Line: string): Integer;
    function TrimLeft(const S: string; Count: Integer): string;
  public
    constructor Create;
    destructor Destroy; override;
    
    function Parse(const YamlString: string): TYamlValue; overload;
    function ParseFromFile(const FileName: string): TYamlValue;
  end;

// Helper functions
function YamlValue: TYamlValue; overload;
function YamlValue(const Value: string): TYamlValue; overload;
function YamlValue(Value: Int64): TYamlValue; overload;
function YamlValue(Value: Double): TYamlValue; overload;
function YamlValue(Value: Boolean): TYamlValue; overload;
function YamlList: TYamlValue; overload;
function YamlMap: TYamlValue; overload;

implementation

{ TYamlValue }

constructor TYamlValue.Create;
begin
  FValueType := yvtNull;
  FList := nil;
  FMap := nil;
end;

destructor TYamlValue.Destroy;
begin
  if Assigned(FList) then
    FList.Free;
  if Assigned(FMap) then
  begin
    FMap.OwnsObjects := True;
    FMap.Free;
  end;
  inherited Destroy;
end;

// ... (rest of the YAML parser implementation)

{ TYamlParser }

constructor TYamlParser.Create;
begin
  FLines := TStringList.Create;
end;

destructor TYamlParser.Destroy;
begin
  FLines.Free;
  inherited Destroy;
end;

function TYamlParser.Parse(const YamlString: string): TYamlValue;
var
  I: Integer;
  Line, Key, Value: string;
  Indent: Integer;
  Root, Current: TYamlValue;
  Stack: TList;
  LastIndent: Integer;
begin
  FLines.Text := YamlString;
  FCurrentLine := 0;
  
  Root := YamlMap;
  Stack := TList.Create;
  try
    Stack.Add(Root);
    LastIndent := -1;
    
    for I := 0 to FLines.Count - 1 do
    begin
      Line := TrimRight(FLines[I]);
      
      // Skip empty lines and comments
      if (Line = '') or (Line[1] = '#') then
        Continue;
        
      // Parse the line
      if ParseValue(Line, Key, Value, Indent) then
      begin
        // Handle indentation
        while (Stack.Count > 1) and (Indent <= LastIndent) do
        begin
          Stack.Delete(Stack.Count - 1);
          if Stack.Count > 0 then
            Current := TYamlValue(Stack[Stack.Count - 1]);
        end;
        
        // Create new value
        if Value = '|' then
        begin
          // Multi-line string
          // Implementation for multi-line strings
        end
        else if Value = '>' then
        begin
          // Folded multi-line string
          // Implementation for folded strings
        end
        else if (Value = '') and (Pos(':', Line) > 0) then
        begin
          // Nested map or list
          Current := YamlMap;
          TYamlValue(Stack[Stack.Count - 1]).Put(Key, Current);
          Stack.Add(Current);
        end
        else if (Value = '[]') or (Value.StartsWith('- ')) then
        begin
          // List
          Current := YamlList;
          TYamlValue(Stack[Stack.Count - 1]).Put(Key, Current);
          Stack.Add(Current);
        end
        else
        begin
          // Simple value
          TYamlValue(Stack[Stack.Count - 1]).Put(Key, ParseScalar(Value));
        end;
        
        LastIndent := Indent;
      end;
    end;
    
    Result := Root;
  finally
    Stack.Free;
  end;
end;

function TYamlParser.ParseFromFile(const FileName: string): TYamlValue;
var
  FileContent: TStringList;
begin
  FileContent := TStringList.Create;
  try
    FileContent.LoadFromFile(FileName);
    Result := Parse(FileContent.Text);
  finally
    FileContent.Free;
  end;
end;

// ... (rest of the YAML parser implementation)

// Helper functions
function YamlValue: TYamlValue;
begin
  Result := TYamlValue.Create;
end;

function YamlValue(const Value: string): TYamlValue;
begin
  Result := TYamlValue.Create;
  Result.FValueType := yvtString;
  Result.FStringValue := Value;
end;

function YamlValue(Value: Int64): TYamlValue;
begin
  Result := TYamlValue.Create;
  Result.FValueType := yvtInteger;
  Result.FIntValue := Value;
end;

function YamlValue(Value: Double): TYamlValue;
begin
  Result := TYamlValue.Create;
  Result.FValueType := yvtFloat;
  Result.FFloatValue := Value;
end;

function YamlValue(Value: Boolean): TYamlValue;
begin
  Result := TYamlValue.Create;
  Result.FValueType := yvtBoolean;
  Result.FBoolValue := Value;
end;

function YamlList: TYamlValue;
begin
  Result := TYamlValue.Create;
  Result.FValueType := yvtList;
  Result.FList := TObjectList.Create(True);
end;

function YamlMap: TYamlValue;
begin
  Result := TYamlValue.Create;
  Result.FValueType := yvtMap;
  Result.FMap := TStringList.Create;
  Result.FMap.OwnsObjects := True;
  Result.FMap.CaseSensitive := False;
  Result.FMap.Sorted := True;
end;

end.

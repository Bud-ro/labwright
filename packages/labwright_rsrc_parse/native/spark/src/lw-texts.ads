with Lw.Octets;

package Lw.Texts with
  Pure,
  Always_Terminates
is

   Max_Used : constant := U32_Last;

   Tab : constant U8 := 16#09#;
   Line_Feed : constant U8 := 16#0a#;
   Carriage_Return : constant U8 := 16#0d#;
   Space : constant U8 := 16#20#;
   Path_Separator : constant U8 := Character'Pos ('/');
   Format_Marker : constant U8 := Character'Pos ('%');

   Description_Run_Min : constant := 6;
   Path_Count_At : constant := 10;
   Path_Components_At : constant := 12;

   function Is_Description_Byte (Value : U8) return Boolean is
     (Octets.Is_Printable (Value) or else Value in Tab | Line_Feed | Carriage_Return);

   function Is_Trimmed (Value : U8) return Boolean is (Value in Space | Tab | Line_Feed | Carriage_Return);

   procedure Put_Bytes (A : Bytes; From : Offset; Count : Offset; Strings : in out Bytes; Used : in out Offset) with
     Pre  => Octets.Fits (A, From, Count) and then Used <= Max_Used and then Count <= Max_Used,
     Post => Used = Used'Old + Count;

   procedure Put_Printable
     (A : Bytes; From : Offset; Count : Offset; Strings : in out Bytes; Used : in out Offset; Length : out Offset)
   with
     Pre  => Octets.Fits (A, From, Count) and then Used <= Max_Used and then Count <= Max_Used,
     Post => Length <= Count and then Used = Used'Old + Length;

   procedure Put_Text
     (A       : Bytes;
      From    : Offset;
      Count   : Offset;
      Strings : in out Bytes;
      Used    : in out Offset;
      Found   : out Boolean;
      Length  : out Offset)
   with
     Pre  => Octets.Fits (A, From, Count) and then Used <= Max_Used and then Count <= Max_Used,
     Post => Length <= Count and then Used = Used'Old + Length and then (if not Found then Length = 0);

   procedure Put_Description
     (A       : Bytes;
      From    : Offset;
      Count   : Offset;
      Strings : in out Bytes;
      Used    : in out Offset;
      Found   : out Boolean;
      Length  : out Offset)
   with
     Pre  => Octets.Fits (A, From, Count) and then Used <= Max_Used and then Count <= Max_Used,
     Post => Length <= Count and then Used = Used'Old + Length and then (if not Found then Length = 0);

   procedure Put_Path
     (A       : Bytes;
      From    : Offset;
      Count   : Offset;
      Strings : in out Bytes;
      Used    : in out Offset;
      Found   : out Boolean;
      Length  : out Offset)
   with
     Pre  => Octets.Fits (A, From, Count) and then Used <= Max_Used and then Count <= Max_Used,
     Post => Length <= Count and then Used = Used'Old + Length and then (if not Found then Length = 0);

   function Has_Integer_Format (A : Bytes; From : Offset; Count : Offset) return Boolean with
     Pre => Octets.Fits (A, From, Count);

end Lw.Texts;

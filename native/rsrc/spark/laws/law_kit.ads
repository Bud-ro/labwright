with Ada.Containers.Ordered_Maps;
with Ada.Containers.Indefinite_Vectors;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Interfaces.C;
with Interfaces.C.Strings;
with System;
with Lw;      use Lw;
with Lw.Rows; use Lw.Rows;

package Law_Kit is

   subtype Doc is System.Address;

   No_Doc : constant Doc := System.Null_Address;

   type Status is (Ok, Not_Rsrc, Too_Large, Out_Of_Memory, Buffer_Too_Small, Invalid_Edit, No_File_Inside) with
     Convention => C;

   Max_Rows : constant := 2 ** 27;

   type Row_Index is range 0 .. Max_Rows - 1;

   type String_Ref is access constant String;

   function S (Text : String) return String_Ref is (new String'(Text));

   type Table_List is array (Positive range <>) of Table_Id;

   type Table_List_Ref is access constant Table_List;

   type Key_Form is (Number_Key, Hex_Key, Fourcc_Key, Enum_Key, Table_Key);

   type Layer is (Stored, Derived, Catalogue);

   package Tally_Maps is new Ada.Containers.Ordered_Maps (U64, U64);

   package Text_Vectors is new Ada.Containers.Indefinite_Vectors (Positive, String);

   type State is record
      Documents  : U64 := 0;
      Violating  : U64 := 0;
      Violations : U64 := 0;
      Examples   : Text_Vectors.Vector;
      Tallies    : Tally_Maps.Map;
   end record;

   type Context is record
      Document : Doc := No_Doc;
      Path     : Unbounded_String;
      Law      : Positive := 1;
      Violated : Boolean := False;
      File     : Natural := 0;
   end record;

   type Check_Proc is access procedure (C : in out Context);

   type File_Proc is access procedure (C : in out Context; Result : Status);

   type Law is record
      Name              : String_Ref;
      Statement         : String_Ref;
      Needs             : Table_List_Ref;
      Check             : Check_Proc := null;
      Finish            : Check_Proc := null;
      On_File           : File_Proc := null;
      Expect_Documents  : U64 := 0;
      Expect_Violations : U64 := 0;
      Reason            : String_Ref := null;
      Pins              : String_Ref := null;
      Key               : Key_Form := Number_Key;
      Key_Enum          : String_Ref := null;
   end record;

   type Law_List is array (Positive range <>) of Law;

   type Law_List_Ref is access constant Law_List;

   Laws : Law_List_Ref;

   type State_List is array (Positive range <>) of State;

   type State_List_Ref is access State_List;

   States : State_List_Ref;

   Shown_Limit : Natural := 3;

   Pinned_Run : Boolean := True;

   Table_Rows : array (Table_Id) of U64 := [others => 0];

   function Count_Of (D : Doc; T : Table_Id) return U32;

   function Layer_Of (T : Table_Id) return Layer;

   function Table_Name (T : Table_Id) return String;

   generic
      type Row is private;
      Table : Table_Id;
   package Rows_Of is
      type Row_Array is array (Row_Index) of aliased Row with
        Convention => C;
      type Row_Access is access constant Row_Array with
        Convention => C, Storage_Size => 0;
      function Get (C : Context; Count : out U32) return Row_Access;
   end Rows_Of;

   type Byte_View is array (U64 range 0 .. 2 ** 40) of aliased U8 with
     Convention => C;

   type Byte_View_Access is access constant Byte_View with
     Convention => C, Storage_Size => 0;

   function Raw_Rows (D : Doc; T : Table_Id; Count : out U32) return Byte_View_Access;

   function Text (C : Context; Content : Span) return String;

   procedure Fail (C : in out Context; T : Table_Id; Row : U32; Message : String);

   procedure Fail_Census (C : in out Context; Message : String);

   procedure Tally (C : in out Context; Key : U64; N : U64 := 1);

   function Img (V : U64) return String;

   function Img (V : I32) return String;

   function Hex (V : U64) return String;

   function Fourcc_Text (V : U32) return String;

   function Fourcc (Text : String) return U32;

   function Enum_Name (Type_Name : String; Value : U64; Found : out Boolean) return String;

   function Key_Text (L : Law; Key : U64) return String;

   type Field_Info is record
      Name   : Interfaces.C.Strings.chars_ptr;
      Doc    : Interfaces.C.Strings.chars_ptr;
      Offset : Interfaces.C.unsigned_short;
      Size   : Interfaces.C.unsigned_short;
      Kind   : Interfaces.C.unsigned_char;
      Is_Key : Interfaces.C.unsigned_char;
      Refers : Interfaces.C.unsigned_short;
      Values : Interfaces.C.Strings.chars_ptr;
   end record with
     Convention => C;

   type Field_Array is array (Natural range 0 .. 255) of Field_Info with
     Convention => C;

   type Field_Access is access constant Field_Array with
     Convention => C, Storage_Size => 0;

   type Table_Info is record
      Table       : Interfaces.C.Strings.chars_ptr;
      Name        : Interfaces.C.Strings.chars_ptr;
      Doc         : Interfaces.C.Strings.chars_ptr;
      Fields      : Field_Access;
      Field_Count : Interfaces.C.unsigned_short;
      Row_Size    : Interfaces.C.unsigned_short;
      Layer       : Interfaces.C.unsigned_char;
   end record with
     Convention => C;

   type Info_Access is access constant Table_Info with
     Convention => C, Storage_Size => 0;

   function Describe (Table : Interfaces.C.unsigned_short) return Info_Access with
     Import, Convention => C, External_Name => "lw_describe";

   Link_Name_Code : constant U16 := Code (T_Derived_Text) + 1;

   Utf8_Text_Code : constant U16 := Code (T_Summary) + 1;

   Type_View_Code : constant U16 := Code (T_Link_Path) + 1;

   Type_View_Tables : constant U16 := 2;

   function Header_Code (T : Table_Id) return U16 is
     (Code (T) + (if Code (T) >= Link_Name_Code then 1 else 0) + (if Code (T) >= Type_View_Code then Type_View_Tables else 0)
      + (if Code (T) >= Utf8_Text_Code then 1 else 0));

   function Table_Count return Interfaces.C.unsigned_short with
     Import, Convention => C, External_Name => "lw_table_count";

   function Describe (T : Table_Id) return Info_Access is (Describe (Interfaces.C.unsigned_short (Header_Code (T))));

   function Catalogue_Text (Content : Span) return String;

   function Field_Value (Rows : Byte_View_Access; At_Byte : U64; Size : Natural) return U64;

end Law_Kit;

with Ada.Containers.Indefinite_Vectors;
with Ada.Containers.Vectors;
with Ada.Strings.Unbounded;
with System;

with Lw;        use Lw;
with Lw.Tables; use Lw.Tables;

package Harness is

   package Byte_Vectors is new Ada.Containers.Vectors (Natural, U8);
   package Section_Vectors is new Ada.Containers.Indefinite_Vectors (Positive, Byte_Array);

   subtype Tag_Text is String (1 .. 4);

   type Block_Spec is record
      Tag       : Tag_Text;
      Sections  : Section_Vectors.Vector;
      First_Id  : I32 := 0;
      Last_Name : Ada.Strings.Unbounded.Unbounded_String;
      Word16    : U32 := 0;
   end record;

   package Block_Vectors is new Ada.Containers.Vectors (Positive, Block_Spec);

   Fixture_Name : constant String := "fixture.vi";

   function Text (Value : String) return Bytes;
   function Tag_Word (Tag : Tag_Text) return U32;
   function Sections (Items : Section_Vectors.Vector) return Section_Vectors.Vector is (Items);
   function Block
     (Tag : Tag_Text; Items : Section_Vectors.Vector; First_Id : I32 := 0; Last_Name : String := ""; Word16 : U32 := 0)
      return Block_Spec
   is ((Tag       => Tag,
        Sections  => Items,
        First_Id  => First_Id,
        Last_Name => Ada.Strings.Unbounded.To_Unbounded_String (Last_Name),
        Word16    => Word16));

   function Build_Rsrc (Blocks : Block_Vectors.Vector) return Bytes;
   Library_Name : constant String := "library";
   Library_Id : constant := 7;
   Library_Word16 : constant := 9;

   function Fixture return Bytes;
   function Deflated (Body_Bytes : Bytes) return Bytes;
   function Pattern (Length : Offset) return Bytes;

   type Outcome is record
      Result : Status;
      Detail : U64;
      Block  : System.Address;
   end record;

   function Parse (File : Bytes; Length : Offset; Flags : U32 := 0) return Outcome;
   function Parse (File : Bytes; Flags : U32 := 0) return Outcome is (Parse (File, File'Length, Flags));
   function Parse_Without_Detail (File : Bytes) return Status;
   function Parse_Sections (File : Bytes; Inflated : Bytes; Loose : Loose_Sections; Flags : U32 := 0) return Outcome;
   function Emit
     (Doc : System.Address; Edits : Tables.Edits; Payloads : Bytes; Payloads_Length : U64; Flags : U32)
      return Outcome;
   function Emit (Doc : System.Address; Edits : Tables.Edits; Payloads : Bytes; Flags : U32) return Outcome is
     (Emit (Doc, Edits, Payloads, U64 (Payloads'Length), Flags));
   procedure Free (Block : System.Address);

   function Block_Size (Block : System.Address) return Offset;
   function Contents (Block : System.Address) return Bytes;
   function Emitted (Block : System.Address) return Bytes;

   function Column_At (Doc : Bytes; Column : Column_Id) return Offset;
   function Column_Length (Doc : Bytes; Column : Column_Id) return Offset;
   function Cell (Doc : Bytes; Column : Column_Id; Row : Offset) return U32;
   function Arena (Doc : Bytes; Column : Arena_Column_Id) return Bytes;
   function Name (Doc : Bytes) return Bytes;
   function Section_Name (Doc : Bytes; Row : Offset) return Bytes;
   function Stored (Doc : Bytes; Row : Offset) return Bytes;
   function Section_Body (Doc : Bytes; Row : Offset) return Bytes;

   type Word_List is array (Offset range <>) of U32;

   function Cells (Doc : Bytes; Column : Column_Id) return Word_List;

   function Bits (Doc : Bytes; Column : Column_Id; Row : Offset) return U64;
   function Strings_Text (Doc : Bytes; At_Offset : U32; Length : U32) return Bytes;

   procedure Add (Records : in out Byte_Vectors.Vector; Raw : Bytes);
   procedure Open (Records : in out Byte_Vectors.Vector; Class : U16; Oid : U16);
   procedure Close (Records : in out Byte_Vectors.Vector);
   procedure Group (Records : in out Byte_Vectors.Vector; Tag : U8);
   procedure Counted (Records : in out Byte_Vectors.Vector; Opcode : U8; Payload : Bytes);
   procedure Bounds (Records : in out Byte_Vectors.Vector; Top : I16; Left : I16; Bottom : I16; Right : I16);
   procedure Child_Ref (Records : in out Byte_Vectors.Vector; Oid : U16);
   procedure Attr8 (Records : in out Byte_Vectors.Vector; Raw : U16; Value : U8);
   procedure Attr16 (Records : in out Byte_Vectors.Vector; Raw : U16; Value : U16);
   procedure Attr32 (Records : in out Byte_Vectors.Vector; Raw : U16; Value : U32);
   function Heap_Body (Records : Byte_Vectors.Vector) return Bytes;
   function Loose_Heap (Tag : Tag_Text; Length : Offset) return Loose_Sections;
   function Parse_Heap (Tag : Tag_Text; Content : Bytes) return Bytes;

   No_Edits : constant Tables.Edits (0 .. -1) := [others => (Sec_Rel => 0, Len => 0, Flags => 0)];
   No_Bytes : constant Bytes (0 .. -1) := [others => 0];

end Harness;

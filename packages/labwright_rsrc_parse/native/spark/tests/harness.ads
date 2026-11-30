with Ada.Containers.Indefinite_Vectors;
with Ada.Containers.Vectors;
with System;

with Lw;        use Lw;
with Lw.Tables; use Lw.Tables;

package Harness is

   package Byte_Vectors is new Ada.Containers.Vectors (Natural, U8);
   package Section_Vectors is new Ada.Containers.Indefinite_Vectors (Positive, Byte_Array);

   subtype Tag_Text is String (1 .. 4);

   type Block_Spec is record
      Tag      : Tag_Text;
      Sections : Section_Vectors.Vector;
      Embedded : Boolean := False;
   end record;

   package Block_Vectors is new Ada.Containers.Vectors (Positive, Block_Spec);

   Fixture_Name : constant String := "fixture.vi";

   function Text (Value : String) return Bytes;
   function Tag_Word (Tag : Tag_Text) return U32;
   function Sections (Items : Section_Vectors.Vector) return Section_Vectors.Vector is (Items);
   function Block (Tag : Tag_Text; Items : Section_Vectors.Vector; Embedded : Boolean := False) return Block_Spec is
     ((Tag => Tag, Sections => Items, Embedded => Embedded));

   function Build_Rsrc (Blocks : Block_Vectors.Vector) return Bytes;
   function Fixture (Embedded : Boolean) return Bytes;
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
   function Parse_Sections (File : Bytes; Inflated : Bytes; Loose : Loose_Sections) return Outcome;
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
   function Stored (Doc : Bytes; Row : Offset) return Bytes;
   function Section_Body (Doc : Bytes; Row : Offset) return Bytes;

   type Word_List is array (Offset range <>) of U32;

   function Cells (Doc : Bytes; Column : Column_Id) return Word_List;

   No_Edits : constant Tables.Edits (0 .. -1) := [others => (Sec_Rel => 0, Len => 0, Flags => 0)];
   No_Bytes : constant Bytes (0 .. -1) := [others => 0];

end Harness;

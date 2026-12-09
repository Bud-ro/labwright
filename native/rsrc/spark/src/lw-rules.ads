with Lw.Rows; use Lw.Rows;

package Lw.Rules with
  Pure
is

   type Rule is
     (Header_Copy, Reserved_Words, Data_Size, Data_Lead, Trailing_Bytes, Section_Gap, Descriptor_Word8,
      Descriptor_Word16, Heap_Length, Type_Length, Link_Count, Link_Terminator, Row_Range, Span_Range, Table_Code,
      File_Row, Block_Order, Data_Order, Name_Order, Section_Body, Deviation_Target, Heap_Records, Record_Scope,
      Record_Form, Item_Form, Typed_Form, C_Heap_Values);

   subtype Deviation_Rule is Rule range Header_Copy .. Link_Terminator;

   subtype File_Rule is Rule range Header_Copy .. Trailing_Bytes;

   function Code (R : Rule) return U16 is (U16 (Rule'Pos (R)));

   function Is_Rule (Raw : U16) return Boolean is (Raw <= Rule'Pos (Rule'Last));

   function Of_Code (Raw : U16) return Rule is (Rule'Val (Raw)) with
     Pre => Is_Rule (Raw);

   Header_Len : constant := 32;
   Reserved_Len : constant := 12;
   Word_Len : constant := 4;
   Half_Word_Len : constant := 2;

   function Target (R : Deviation_Rule) return Table_Id is
     (case R is
        when File_Rule => T_File,
        when Section_Gap | Descriptor_Word8 | Descriptor_Word16 => T_Section,
        when Heap_Length => T_Heap,
        when Type_Length => T_Type,
        when Link_Count | Link_Terminator => T_Link_List);

   function Fixed_Len (R : Deviation_Rule) return Boolean is (R not in Data_Lead | Trailing_Bytes | Section_Gap);

   function Deviation_Len (R : Deviation_Rule) return U32 is
     (case R is
        when Header_Copy => Header_Len,
        when Reserved_Words => Reserved_Len,
        when Type_Length | Link_Terminator => Half_Word_Len,
        when others => Word_Len)
   with Pre => Fixed_Len (R);

   type Fault_Reason is
     (Heap_Too_Short, Heap_Truncated, Heap_Unknown_Lead, Heap_Marker, Heap_List_Lead, Heap_Item_Tag, Heap_Wide_Escape,
      Heap_Reference_Form, Heap_Close_List, Heap_Close_Unopened, Heap_Close_Mismatch, Nested_File_Refused,
      Types_Undecoded, Reencode_Differs, Type_Map_Undecoded, Heap_Types_Undecoded, Link_Undecoded, Link_Stopped,
      Data_Space_No_Context, Data_Space_Undecoded, Data_Space_Stopped, Declared_Undecoded, Heap_Length_Width);

   function Code (R : Fault_Reason) return U32 is (U32 (Fault_Reason'Pos (R)));

   type Section_Field is (F_Tag, F_Id, F_Name, F_Data_Order, F_Name_Order, F_Compressed, F_Body_Table, F_Body);
   type Opaque_Field is (F_Bytes);
   type Deviation_Field is (F_Rule, F_Table, F_Row, F_Bytes);
   type Heap_Field is (F_Section, F_Records, F_Tail);
   type Record_Field is (F_End, F_Id, F_Shape, F_Form, F_Value, F_Extent);
   type Item_Field is (F_Value, F_Kind);
   type Type_Field is (F_Code, F_Flags, F_Shape, F_Has_Label, F_Label);
   type Map_Field is (F_Section, F_Form, F_Pool, F_First, F_Entries);

   type Refusal is record
      Table : U16;
      Field : U16;
      Row   : U32;
      Rule  : U32;
   end record with
     Convention => C;

   for Refusal use record
      Table at 0 range 0 .. 15;
      Field at 2 range 0 .. 15;
      Row   at 4 range 0 .. 31;
      Rule  at 8 range 0 .. 31;
   end record;

   No_Refusal : constant Refusal := (Table => 0, Field => 0, Row => 0, Rule => U32'Last);

end Lw.Rules;

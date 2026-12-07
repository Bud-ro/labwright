with Lw.Rows;  use Lw.Rows;
with Lw.Types; use Lw.Types;
with Lw.Maps;  use Lw.Maps;
with Lw.Container_Spec; use Lw.Container_Spec;
with Lw.Document_Spec;  use Lw.Document_Spec;

package Lw.Emit with
  Pure,
  Always_Terminates
is

   type Status is (Ok, Too_Small, Too_Large, Invalid);

   for Status use (Ok => 0, Too_Small => 1, Too_Large => 2, Invalid => 3);

   procedure Heap_Body
     (Heap_Index : Big;
      Heaps      : Heap_Array;
      Records    : Record_Array;
      Items      : Item_Array;
      Deviations : Deviation_Array;
      Pool       : Byte_Array;
      Scopes     : in out U32_Array;
      Target     : in out Byte_Array;
      Total      : out Big;
      State      : out Status)
   with
     Pre => Heaps'First = 0 and then Records'First = 0 and then Items'First = 0 and then Deviations'First = 0
       and then Pool'First = 0 and then Scopes'First = 0 and then Target'First = 0 and then Heap_Index >= 0;

   procedure Write
     (File       : Rows.File_Row;
      Sections   : Section_Array;
      Deviations : Deviation_Array;
      Heaps      : Heap_Array;
      Records    : Record_Array;
      Items      : Item_Array;
      Opaques    : Opaque_Array;
      Type_Rows  : Type_Array;
      Word_Rows  : Word_Array;
      Text_Rows  : Text_Array;
      Pools      : Pool_Array;
      Maps       : Map_Array;
      Entry_Rows : Entry_Array;
      Heap_Types : Heap_Types_Array;
      Type_Dev   : in out U32_Array;
      Pool       : Byte_Array;
      Ext        : Byte_Array;
      Ext_At     : U32_Array;
      Ext_Len    : U32_Array;
      Order      : in out U32_Array;
      By_Name    : in out U32_Array;
      Names      : in out U32_Array;
      Sec_Rels   : in out U32_Array;
      Gap_Dev    : in out U32_Array;
      Word8_Dev  : in out U32_Array;
      Word16_Dev : in out U32_Array;
      Payloads   : in out U32_Array;
      Heap_Dev   : in out U32_Array;
      Firsts     : in out U32_Array;
      Scopes     : in out U32_Array;
      Target     : in out Byte_Array;
      Files      : out File_Devs;
      Shape      : out Frame;
      Total      : out Big;
      State      : out Status)
   with
     Pre => Sections'First = 0 and then Deviations'First = 0 and then Heaps'First = 0 and then Records'First = 0
       and then Items'First = 0 and then Opaques'First = 0 and then Type_Rows'First = 0 and then Word_Rows'First = 0
       and then Text_Rows'First = 0 and then Pools'First = 0 and then Maps'First = 0 and then Entry_Rows'First = 0
       and then Heap_Types'First = 0 and then Type_Dev'First = 0 and then Pool'First = 0 and then Ext'First = 0
       and then Ext_At'First = 0 and then Ext_Len'First = 0 and then Order'First = 0 and then By_Name'First = 0
       and then Names'First = 0 and then Sec_Rels'First = 0 and then Gap_Dev'First = 0 and then Word8_Dev'First = 0
       and then Word16_Dev'First = 0 and then Payloads'First = 0 and then Heap_Dev'First = 0 and then Firsts'First = 0
       and then Scopes'First = 0 and then Target'First = 0,
     Post => (if State = Ok then
                Total in 0 .. Target'Length
                and then Container_Encodes
                           (File, Sections, Deviations, Pool, Files, Gap_Dev, Word8_Dev, Word16_Dev, Order, By_Name,
                            Firsts, Sec_Rels, Payloads, Names, Shape, Target (0 .. Total - 1))
                and then Bodies_Encode
                           (Sections, Heaps, Records, Items, Opaques, Deviations, Pool, Ext, Ext_At, Ext_Len, Heap_Dev,
                            Sec_Rels, Payloads, Target (0 .. Total - 1)));

   procedure Body_Lengths
     (Sections   : Section_Array;
      Deviations : Deviation_Array;
      Heaps      : Heap_Array;
      Records    : Record_Array;
      Items      : Item_Array;
      Opaques    : Opaque_Array;
      Type_Rows  : Type_Array;
      Word_Rows  : Word_Array;
      Text_Rows  : Text_Array;
      Pools      : Pool_Array;
      Maps       : Map_Array;
      Entry_Rows : Entry_Array;
      Heap_Types : Heap_Types_Array;
      Type_Dev   : in out U32_Array;
      Heap_Dev   : in out U32_Array;
      Pool       : Byte_Array;
      Ext_Len    : U32_Array;
      Payloads   : in out U32_Array;
      State      : out Status)
   with
     Pre => Sections'First = 0 and then Deviations'First = 0 and then Heaps'First = 0 and then Records'First = 0
       and then Items'First = 0 and then Opaques'First = 0 and then Type_Rows'First = 0 and then Word_Rows'First = 0
       and then Text_Rows'First = 0 and then Pools'First = 0 and then Maps'First = 0 and then Entry_Rows'First = 0
       and then Heap_Types'First = 0 and then Type_Dev'First = 0 and then Heap_Dev'First = 0 and then Pool'First = 0
       and then Ext_Len'First = 0 and then Payloads'First = 0;

   procedure Extents
     (Sections   : Section_Array;
      Deviations : Deviation_Array;
      Heaps      : Heap_Array;
      Records    : Record_Array;
      Items      : Item_Array;
      Opaques    : Opaque_Array;
      Type_Rows  : Type_Array;
      Word_Rows  : Word_Array;
      Text_Rows  : Text_Array;
      Pools      : Pool_Array;
      Maps       : Map_Array;
      Entry_Rows : Entry_Array;
      Heap_Types : Heap_Types_Array;
      Type_Dev   : in out U32_Array;
      Pool       : Byte_Array;
      Ext_Len    : U32_Array;
      Order      : in out U32_Array;
      By_Name    : in out U32_Array;
      Names      : in out U32_Array;
      Gap_Dev    : in out U32_Array;
      Word8_Dev  : in out U32_Array;
      Word16_Dev : in out U32_Array;
      Payloads   : in out U32_Array;
      Heap_Dev   : in out U32_Array;
      Sec_Rels   : in out U32_Array;
      Firsts     : in out U32_Array;
      Scopes     : in out U32_Array;
      Marks      : in out Extent_Array;
      Mark_Count : out Big;
      State      : out Status)
   with
     Pre => Sections'First = 0 and then Deviations'First = 0 and then Heaps'First = 0 and then Records'First = 0
       and then Items'First = 0 and then Opaques'First = 0 and then Type_Rows'First = 0 and then Word_Rows'First = 0
       and then Text_Rows'First = 0 and then Pools'First = 0 and then Maps'First = 0 and then Entry_Rows'First = 0
       and then Heap_Types'First = 0 and then Type_Dev'First = 0 and then Pool'First = 0 and then Ext_Len'First = 0
       and then Order'First = 0 and then By_Name'First = 0 and then Names'First = 0 and then Gap_Dev'First = 0
       and then Word8_Dev'First = 0 and then Word16_Dev'First = 0 and then Payloads'First = 0
       and then Heap_Dev'First = 0 and then Sec_Rels'First = 0 and then Firsts'First = 0 and then Scopes'First = 0
       and then Marks'First = 0,
     Post => Mark_Count in 0 .. Marks'Length;

end Lw.Emit;

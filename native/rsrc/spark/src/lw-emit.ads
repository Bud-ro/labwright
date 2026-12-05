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
      Heaps      : Heap_Table;
      Records    : Record_Table;
      Items      : Item_Table;
      Deviations : Deviation_Table;
      Pool       : Bytes;
      Scopes     : in out Words;
      Target     : in out Bytes;
      Total      : out Big;
      State      : out Status)
   with
     Pre => Heap_Index >= 0;

   procedure Write
     (File       : Rows.File_Row;
      Sections   : Section_Table;
      Deviations : Deviation_Table;
      Heaps      : Heap_Table;
      Records    : Record_Table;
      Items      : Item_Table;
      Opaques    : Opaque_Table;
      Type_Rows  : Type_Table;
      Word_Rows  : Word_Table;
      Text_Rows  : Text_Table;
      Pools      : Pool_Table;
      Maps       : Map_Table;
      Entry_Rows : Entry_Table;
      Heap_Types : Heap_Types_Table;
      Type_Dev   : in out Words;
      Pool       : Bytes;
      Ext        : Bytes;
      Ext_At     : Words;
      Ext_Len    : Words;
      Order      : in out Words;
      By_Name    : in out Words;
      Names      : in out Words;
      Sec_Rels   : in out Words;
      Gap_Dev    : in out Words;
      Word8_Dev  : in out Words;
      Word16_Dev : in out Words;
      Payloads   : in out Words;
      Heap_Dev   : in out Words;
      Firsts     : in out Words;
      Scopes     : in out Words;
      Target     : in out Bytes;
      Files      : out File_Devs;
      Shape      : out Frame;
      Total      : out Big;
      State      : out Status)
   with
     Post => (if State = Ok then
                Total in 0 .. Target'Length
                and then Container_Encodes
                           (File, Sections, Deviations, Pool, Files, Gap_Dev, Word8_Dev, Word16_Dev, Order, By_Name,
                            Firsts, Sec_Rels, Payloads, Names, Shape, Target (0 .. Total - 1))
                and then Bodies_Encode
                           (Sections, Heaps, Records, Items, Opaques, Deviations, Pool, Ext, Ext_At, Ext_Len, Heap_Dev,
                            Sec_Rels, Payloads, Target (0 .. Total - 1)));

   procedure Extents
     (Sections   : Section_Table;
      Deviations : Deviation_Table;
      Heaps      : Heap_Table;
      Records    : Record_Table;
      Items      : Item_Table;
      Opaques    : Opaque_Table;
      Type_Rows  : Type_Table;
      Word_Rows  : Word_Table;
      Text_Rows  : Text_Table;
      Pools      : Pool_Table;
      Maps       : Map_Table;
      Entry_Rows : Entry_Table;
      Heap_Types : Heap_Types_Table;
      Type_Dev   : in out Words;
      Pool       : Bytes;
      Ext_Len    : Words;
      Order      : in out Words;
      By_Name    : in out Words;
      Names      : in out Words;
      Gap_Dev    : in out Words;
      Word8_Dev  : in out Words;
      Word16_Dev : in out Words;
      Payloads   : in out Words;
      Heap_Dev   : in out Words;
      Sec_Rels   : in out Words;
      Firsts     : in out Words;
      Scopes     : in out Words;
      Marks      : in out Extent_Table;
      Mark_Count : out Big;
      State      : out Status)
   with
     Post => Mark_Count in 0 .. Marks'Length;

end Lw.Emit;

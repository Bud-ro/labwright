with Lw.Rows; use Lw.Rows;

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
      Scopes     : in out Words;
      Target     : in out Bytes;
      Total      : out Big;
      State      : out Status);

end Lw.Emit;

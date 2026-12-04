with Lw.Rows;        use Lw.Rows;
with Lw.Heap_Stream; use Lw.Heap_Stream;
with Lw.Cursor;      use Lw.Cursor;

package Lw.Heap_Write with
  Pure,
  Always_Terminates
is

   Saturated : constant := 2 ** 33;

   procedure Record_Len (Rec : Record_Row; Items : Item_Table; Len : out Big; Ok : out Boolean) with
     Post => (if Ok then Len in 0 .. Saturated);

   procedure Body_Len
     (Records : Record_Table;
      First   : Big;
      Count   : Big;
      Items   : Item_Table;
      Tail    : Big;
      Len     : out Big;
      Ok      : out Boolean)
   with
     Pre  => First >= 0 and then Count >= 0 and then Tail in 0 .. U32_Last,
     Post => (if Ok then Len in 0 .. 2 ** 40);

   procedure Write_Body
     (Records    : Record_Table;
      First      : Big;
      Count      : Big;
      Items      : Item_Table;
      Pool       : Bytes;
      Tail       : Span;
      Length_Dev : Span;
      Has_Length : Boolean;
      Scopes     : in out Words;
      Target     : in out Bytes;
      At_Offset  : Big;
      Len        : Big;
      Ok         : out Boolean)
   with
     Pre  => First >= 0 and then Count >= 0 and then Fits (Target'Length, At_Offset, Len),
     Post => (if Ok then
                Heap_Encodes
                  (Records, First, First + Count, Items, Pool, Has_Length, Length_Dev, Tail, Target, At_Offset, Len)
                and then Kept (Target'Old, Target, At_Offset, At_Offset + Len));

end Lw.Heap_Write;

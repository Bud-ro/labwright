with Lw.Rows;        use Lw.Rows;
with Lw.Heap_Stream; use Lw.Heap_Stream;
with Lw.Heap_Format; use Lw.Heap_Format;
with Lw.Cursor;      use Lw.Cursor;
with Lw.Heap_Spec;
with Lw.Heap_Complete;

package Lw.Heap_Write with
  Pure,
  Always_Terminates
is

   Saturated : constant := 2 ** 33;

   Margin_Last : constant := U32_Last - List_Items_At;

   procedure Record_Len (Rec : Record_Row; Items : Item_Array; Len : out Big; Ok : out Boolean) with
     Pre => Items'First = 0,
     Post => (if Ok then Len in 0 .. Saturated)
       and then (if Lw.Heap_Complete.Rec_Shaped (Rec, Items) then Ok and then Len = Lw.Heap_Spec.Size (Rec, Items));

   procedure Body_Len
     (Records : Record_Array;
      First   : Big;
      Count   : Big;
      Items   : Item_Array;
      Tail    : Big;
      Len     : out Big;
      Ok      : out Boolean)
   with
     Pre  => Records'First = 0 and then Items'First = 0 and then First >= 0 and then Count >= 0
       and then Tail in 0 .. U32_Last,
     Post => (if Ok then Len in 0 .. 2 ** 40)
       and then (if Lw.Heap_Complete.Shaped (Records, First, Count, Items) then
                   Ok
                   and then Len
                            = Big'Min
                                (Saturated,
                                 Length_Word + Tail + Lw.Heap_Complete.Sum (Records, First, Items, First + Count)));

   procedure Write_Body
     (Records    : Record_Array;
      First      : Big;
      Count      : Big;
      Items      : Item_Array;
      Pool       : Byte_Array;
      Tail       : Span;
      Length_Dev : Span;
      Has_Length : Boolean;
      Scopes     : in out U32_Array;
      Target     : in out Byte_Array;
      At_Offset  : Big;
      Len        : Big;
      Ok         : out Boolean)
   with
     Pre  => Records'First = 0 and then Items'First = 0 and then Pool'First = 0 and then Scopes'First = 0
       and then Target'First = 0 and then First >= 0 and then Count >= 0
       and then Fits (Target'Length, At_Offset, Len),
     Post => (if Ok then
                Heap_Encodes
                  (Records, First, First + Count, Items, Pool, Has_Length, Length_Dev, Tail, Target, At_Offset, Len)
                and then Kept (Target'Old, Target, At_Offset, At_Offset + Len))
       and then (if First <= Records'Length - Count
                   and then Lw.Heap_Complete.Writable
                              (Records, First, First + Count, Items, Pool, Has_Length, Length_Dev, Tail, Len)
                   and then At_Offset + Len <= Margin_Last and then Count <= Scopes'Length
                 then Ok);

end Lw.Heap_Write;

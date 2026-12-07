with Lw.Heap_Format;       use Lw.Heap_Format;
with Lw.Heap_Stream_Lemmas; use Lw.Heap_Stream_Lemmas;

package body Lw.Heap_Frames is

   procedure Heap_Bytes
     (Records    : Record_Array;
      First      : Big;
      Last       : Big;
      Items      : Item_Array;
      Pool       : Byte_Array;
      Has_Length : Boolean;
      Length_Dev : Span;
      Tail       : Span;
      B1         : Byte_Array;
      B2         : Byte_Array;
      Base       : Big;
      Len        : Big)
   is
      Head : constant Big := Before (Records, First, Items, Last);
      Pops : constant Big := Pops_Len (Records, First, Last - 1, Last);
   begin
      pragma Assert (Tail_At (Records, First, Items, Last) = Head + Pops);
      Same_Part (B1, B2, Base, Len, 0, Length_Word);
      Length_Bytes (Has_Length, Length_Dev, Pool, B1, B2, Base, Len);
      Same_Part (B1, B2, Base, Len, 0, Head);
      Upto_Bytes (Records, First, Items, Pool, Last, B1, B2, Base);
      Same_Part (B1, B2, Base, Len, Head, Pops);
      Pops_Bytes (Records, First, Last - 1, Last, B1, B2, Base + Head);
      Same_Part (B1, B2, Base, Len, Head + Pops, Big (Tail.Len));
      pragma Assert
        (Same (B2, Base + Tail_At (Records, First, Items, Last), Pool, Big (Tail.First), Big (Tail.Len)));
   end Heap_Bytes;

end Lw.Heap_Frames;

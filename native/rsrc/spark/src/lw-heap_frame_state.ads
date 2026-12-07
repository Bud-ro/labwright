with Lw.Rows;              use Lw.Rows;
with Lw.Heap_Format;       use Lw.Heap_Format;
with Lw.Heap_Spec;         use Lw.Heap_Spec;
with Lw.Heap_Stream;       use Lw.Heap_Stream;
with Lw.Heap_Frame_Lemmas; use Lw.Heap_Frame_Lemmas;
with Lw.Octets;            use Lw.Octets;

package Lw.Heap_Frame_State with
  Pure,
  Ghost,
  Always_Terminates
is

   function Ordered (Scopes : U32_Array; Depth : Big) return Boolean is
     (Scopes'First = 0 and then Depth in 0 .. Scopes'Length
      and then (for all D1 in 0 .. Depth - 1 => (for all D2 in D1 + 1 .. Depth - 1 => Scopes (D1) < Scopes (D2))));

   function Open_Scopes (Records : Record_Array; Count : Big; Scopes : U32_Array; Depth : Big) return Boolean is
     (Records'First = 0 and then Scopes'First = 0 and then Depth in 0 .. Scopes'Length
      and then (for all D in 0 .. Depth - 1 =>
                  Big (Scopes (D)) < Count and then Big (Scopes (D)) < Records'Length
                  and then Records (Big (Scopes (D))).Scope_End = Open_End
                  and then not Has (Records (Big (Scopes (D))).Form, Unclosed)));

   function Framed
     (Records    : Record_Array;
      First      : Big;
      Count      : Big;
      Items      : Item_Array;
      Item_Count : Big;
      Pool       : Byte_Array;
      Pool_Len   : Big;
      Scopes     : U32_Array;
      Depth      : Big;
      Content    : Byte_Array;
      P          : Big)
      return Boolean;

   procedure Framed_Bounds
     (Records    : Record_Array;
      First      : Big;
      Count      : Big;
      Items      : Item_Array;
      Item_Count : Big;
      Pool       : Byte_Array;
      Pool_Len   : Big;
      Scopes     : U32_Array;
      Depth      : Big;
      Content    : Byte_Array;
      P          : Big)
   with
     Pre  => Records'First = 0 and then Scopes'First = 0
       and then Framed (Records, First, Count, Items, Item_Count, Pool, Pool_Len, Scopes, Depth, Content, P),
     Post => First >= 0 and then Count in First .. Records'Length and then Count <= Max_Rows
       and then Item_Count in 0 .. Items'Length and then Pool_Len in 0 .. Pool'Length
       and then Depth in 0 .. Scopes'Length and then Content'Length <= U32_Last and then P in 0 .. Content'Length
       and then (if Depth > 0 then
                   Big (Scopes (Depth - 1)) in First .. Count - 1
                   and then Records (Big (Scopes (Depth - 1))).Scope_End = Open_End
                   and then not Has (Records (Big (Scopes (Depth - 1))).Form, Unclosed));

   procedure Framed_Start
     (Records    : Record_Array;
      First      : Big;
      Items      : Item_Array;
      Item_Count : Big;
      Pool       : Byte_Array;
      Pool_Len   : Big;
      Scopes     : U32_Array;
      Content    : Byte_Array)
   with
     Pre  => Records'First = 0 and then Items'First = 0 and then Pool'First = 0 and then Scopes'First = 0
       and then Content'First = 0 and then First in 0 .. Records'Length and then First <= Max_Rows
       and then Item_Count in 0 .. Items'Length
       and then Pool_Len in 0 .. Pool'Length and then Content'Length in Length_Word .. U32_Last,
     Post => Framed (Records, First, First, Items, Item_Count, Pool, Pool_Len, Scopes, 0, Content, Length_Word);

   procedure Framed_Finish
     (Records    : Record_Array;
      First      : Big;
      Count      : Big;
      I0         : Item_Array;
      Items      : Item_Array;
      Item_Count : Big;
      P0         : Byte_Array;
      Pool       : Byte_Array;
      PL0        : Big;
      Scopes     : U32_Array;
      Content    : Byte_Array;
      P          : Big;
      Has_Length : Boolean;
      Length_Dev : Span;
      Tail       : Span)
   with
     Pre  => Records'First = 0 and then I0'First = 0 and then Items'First = 0 and then P0'First = 0
       and then Pool'First = 0 and then Content'First = 0
       and then Framed (Records, First, Count, I0, Item_Count, P0, PL0, Scopes, 0, Content, P)
       and then Tables_Agree (I0, Items, P0, Pool, Item_Count, PL0)
       and then Length_Encodes (Has_Length, Length_Dev, Pool, Content, 0, Content'Length)
       and then Content'Length >= Length_Word
       and then P + Big (Tail.Len) = Content'Length
       and then Fits (Pool'Length, Big (Tail.First), Big (Tail.Len))
       and then Same (Content, P, Pool, Big (Tail.First), Big (Tail.Len)),
     Post => Heap_Encodes (Records, First, Count, Items, Pool, Has_Length, Length_Dev, Tail, Content, 0, Content'Length);

   procedure After_Close
     (R0         : Record_Array;
      Records    : Record_Array;
      First      : Big;
      Count      : Big;
      I0         : Item_Array;
      Items      : Item_Array;
      Item_Count : Big;
      P0         : Byte_Array;
      Pool       : Byte_Array;
      Pool_Len   : Big;
      S0         : U32_Array;
      Scopes     : U32_Array;
      Depth      : Big;
      Content    : Byte_Array;
      P          : Big)
   with
     Pre  => R0'First = 0 and then Records'First = 0 and then I0'First = 0 and then Items'First = 0
       and then P0'First = 0 and then Pool'First = 0 and then S0'First = 0 and then Scopes'First = 0
       and then Content'First = 0 and then Depth in 0 .. S0'Length - 1
       and then Framed (R0, First, Count, I0, Item_Count, P0, Pool_Len, S0, Depth + 1, Content, P)
       and then Items = I0 and then Pool = P0 and then Scopes = S0
       and then Changed_At (R0, Records, Big (S0 (Depth)))
       and then Same_Fields (R0 (Big (S0 (Depth))), Records (Big (S0 (Depth))))
       and then R0 (Big (S0 (Depth))).Form = Records (Big (S0 (Depth))).Form
       and then Big (Records (Big (S0 (Depth))).Scope_End) = Count
       and then Close_Encodes (Records (Big (S0 (Depth))), Content, P)
       and then P + Pair_Len <= Content'Length,
     Post => Framed (Records, First, Count, Items, Item_Count, Pool, Pool_Len, Scopes, Depth, Content, P + Pair_Len);

   procedure After_Append
     (R0         : Record_Array;
      Records    : Record_Array;
      First      : Big;
      Count      : Big;
      I0         : Item_Array;
      Items      : Item_Array;
      IC0        : Big;
      Item_Count : Big;
      P0         : Byte_Array;
      Pool       : Byte_Array;
      PL0        : Big;
      Pool_Len   : Big;
      S0         : U32_Array;
      Scopes     : U32_Array;
      D0         : Big;
      Depth      : Big;
      Content    : Byte_Array;
      P          : Big;
      Advance    : Big)
   with
     Pre  => R0'First = 0 and then Records'First = 0 and then I0'First = 0 and then Items'First = 0
       and then P0'First = 0 and then Pool'First = 0 and then S0'First = 0 and then Scopes'First = 0
       and then Content'First = 0 and then Framed (R0, First, Count, I0, IC0, P0, PL0, S0, D0, Content, P)
       and then Count < Max_Rows and then Count < Records'Length
       and then Tables_Agree (I0, Items, P0, Pool, IC0, PL0)
       and then Item_Count in IC0 .. Items'Length and then Pool_Len in PL0 .. Pool'Length
       and then Changed_At (R0, Records, Count)
       and then Encodes (Records (Count), Items, Pool, Content, P)
       and then Advance = Size (Records (Count), Items)
       and then Fits (Content'Length, P, Advance)
       and then Records (Count).Scope_End = (if Opens (Records (Count).Shape) then Open_End else U32 (Count + 1))
       and then not Has (Records (Count).Form, Unclosed)
       and then (if Records (Count).Shape = Code (List) then
                   Big (Records (Count).Value) + Big (Records (Count).Extent) <= Item_Count)
       and then (if Records (Count).Shape = Code (Counted) then
                   Big (Records (Count).Value) + Big (Records (Count).Extent) <= Pool_Len)
       and then Scopes'Length = S0'Length
       and then (if Opens (Records (Count).Shape) then
                   D0 < S0'Length and then Depth = D0 + 1 and then Big (Scopes (D0)) = Count
                   and then (for all D in 0 .. D0 - 1 => Scopes (D) = S0 (D))
                 else Depth = D0 and then (for all D in 0 .. D0 - 1 => Scopes (D) = S0 (D))),
     Post => Framed (Records, First, Count + 1, Items, Item_Count, Pool, Pool_Len, Scopes, Depth, Content, P + Advance);

   procedure After_Stop
     (R0         : Record_Array;
      Records    : Record_Array;
      First      : Big;
      Count      : Big;
      I0         : Item_Array;
      Items      : Item_Array;
      IC0        : Big;
      Item_Count : Big;
      P0         : Byte_Array;
      Pool       : Byte_Array;
      PL0        : Big;
      Pool_Len   : Big;
      S0         : U32_Array;
      Scopes     : U32_Array;
      Depth      : Big;
      Content    : Byte_Array;
      P          : Big)
   with
     Pre  => R0'First = 0 and then Records'First = 0 and then I0'First = 0 and then Items'First = 0
       and then P0'First = 0 and then Pool'First = 0 and then S0'First = 0 and then Scopes'First = 0
       and then Content'First = 0 and then Framed (R0, First, Count, I0, IC0, P0, PL0, S0, Depth, Content, P)
       and then Records = R0 and then Scopes = S0
       and then Tables_Agree (I0, Items, P0, Pool, IC0, PL0)
       and then Item_Count in IC0 .. Items'Length and then Pool_Len in PL0 .. Pool'Length,
     Post => Framed (Records, First, Count, Items, Item_Count, Pool, Pool_Len, Scopes, Depth, Content, P);

   procedure After_Unclose
     (R0         : Record_Array;
      Records    : Record_Array;
      First      : Big;
      Count      : Big;
      Items      : Item_Array;
      Item_Count : Big;
      Pool       : Byte_Array;
      Pool_Len   : Big;
      Scopes     : U32_Array;
      Depth      : Big;
      Content    : Byte_Array;
      P          : Big)
   with
     Pre  => R0'First = 0 and then Records'First = 0 and then Items'First = 0 and then Pool'First = 0
       and then Scopes'First = 0 and then Content'First = 0 and then Depth in 0 .. Scopes'Length - 1
       and then Count > First
       and then Framed (R0, First, Count, Items, Item_Count, Pool, Pool_Len, Scopes, Depth + 1, Content, P)
       and then Changed_At (R0, Records, Big (Scopes (Depth)))
       and then Same_Fields (R0 (Big (Scopes (Depth))), Records (Big (Scopes (Depth))))
       and then Unclosed_Only (R0 (Big (Scopes (Depth))).Form, Records (Big (Scopes (Depth))).Form)
       and then Has (Records (Big (Scopes (Depth))).Form, Unclosed)
       and then Big (Records (Big (Scopes (Depth))).Scope_End) = Count,
     Post => Framed (Records, First, Count, Items, Item_Count, Pool, Pool_Len, Scopes, Depth, Content, P);

   procedure Length_Pool
     (Has_Length : Boolean; Length_Dev : Span; P0 : Byte_Array; Pool : Byte_Array; PL0 : Big; Content : Byte_Array)
   with
     Pre  => P0'First = 0 and then Pool'First = 0 and then Content'First = 0 and then Content'Length >= Length_Word
       and then PL0 in 0 .. P0'Length and then PL0 <= Pool'Length
       and then Length_Encodes (Has_Length, Length_Dev, P0, Content, 0, Content'Length)
       and then (if Has_Length then Big (Length_Dev.First) + Length_Word <= PL0)
       and then (for all X in 0 .. PL0 - 1 => Pool (X) = P0 (X)),
     Post => Length_Encodes (Has_Length, Length_Dev, Pool, Content, 0, Content'Length);

end Lw.Heap_Frame_State;

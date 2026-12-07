with Lw.Rows;           use Lw.Rows;
with Lw.Rules;          use Lw.Rules;
with Lw.Octets;         use Lw.Octets;
with Lw.Container;      use Lw.Container;
with Lw.Container_Spec; use Lw.Container_Spec;
with Lw.Heap_Stream;    use Lw.Heap_Stream;

package Lw.Document_Spec with
  Pure,
  Always_Terminates
is

   function Dev_Span (Devs : Deviation_Array; D : U32) return Span is
     (if Big (D) < Devs'Length then Devs (Big (D)).Content else Empty) with
     Pre => Devs'First = 0;

   function Is_Typed (Body_Table : U16) return Boolean is
     (Body_Table = Code (T_Type_Pool) or else Body_Table = Code (T_Type_Map)
      or else Body_Table = Code (T_Heap_Types));

   function Heaps_Indexed (Devs : Deviation_Array; Heap_Dev : U32_Array; Heaps : Big) return Boolean is
     (Devs'First = 0 and then Heap_Dev'First = 0 and then Heaps in 0 .. Heap_Dev'Length
      and then (for all H in 0 .. Heaps - 1 => Last_Match (Devs, Heap_Length, H, Heap_Dev (H))))
   with Ghost;

   function Slot (SR : U32_Array; R : Big) return Big is (Start_Of (SR, R) + Word) with
     Pre => SR'First = 0 and then R in SR'Range;

   function Heap_Image
     (Heap     : Heap_Row;
      Records  : Record_Array;
      Items    : Item_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Length   : U32;
      B        : Byte_Array;
      At_Offset : Big;
      Len      : Big) return Boolean
   is
     (Records'First = 0 and then Items'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then B'First = 0
       and then Heap_Encodes
        (Records, Big (Heap.Records_First), Big (Heap.Records_First) + Big (Heap.Records_Count), Items, Pool,
         Length /= None, Dev_Span (Devs, Length), Heap.Tail, B, At_Offset, Len))
   with Ghost;

   function Body_Image
     (Sections : Section_Array;
      Heaps    : Heap_Array;
      Records  : Record_Array;
      Items    : Item_Array;
      Opaques  : Opaque_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Ext      : Byte_Array;
      Ext_At   : U32_Array;
      Ext_Len  : U32_Array;
      Heap_Dev : U32_Array;
      SR       : U32_Array;
      Payloads : U32_Array;
      R        : Big;
      B        : Byte_Array) return Boolean
   with
     Ghost,
     Pre  => Sections'First = 0 and then Heaps'First = 0 and then Records'First = 0 and then Items'First = 0
       and then Opaques'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Ext'First = 0
       and then Ext_At'First = 0 and then Ext_Len'First = 0 and then Heap_Dev'First = 0 and then SR'First = 0
       and then Payloads'First = 0 and then B'First = 0 and then R in Sections'Range and then R in Ext_At'Range
       and then R in Ext_Len'Range and then R in SR'Range
       and then R in Payloads'Range,
     Post => Body_Image'Result
             = (if Ext_Len (R) /= None then
                  Payloads (R) = Ext_Len (R)
                  and then Fits (Ext'Length, Big (Ext_At (R)), Big (Ext_Len (R)))
                  and then Fits (B'Length, Slot (SR, R), Big (Ext_Len (R)))
                  and then Same (B, Slot (SR, R), Ext, Big (Ext_At (R)), Big (Ext_Len (R)))
                elsif Sections (R).Body_Table = Code (T_Heap) then
                  Big (Sections (R).Head) < Heaps'Length and then Big (Sections (R).Head) < Heap_Dev'Length
                  and then Heap_Image
                             (Heaps (Big (Sections (R).Head)), Records, Items, Devs, Pool, Heap_Dev (Big (Sections (R).Head)), B,
                              Slot (SR, R), Big (Payloads (R)))
                elsif Is_Typed (Sections (R).Body_Table) then True
                else
                  Big (Sections (R).Head) < Opaques'Length
                  and then Payloads (R) = Opaques (Big (Sections (R).Head)).Content.Len
                  and then Fits (Pool'Length, Big (Opaques (Big (Sections (R).Head)).Content.First), Big (Payloads (R)))
                  and then Fits (B'Length, Slot (SR, R), Big (Payloads (R)))
                  and then Same (B, Slot (SR, R), Pool, Big (Opaques (Big (Sections (R).Head)).Content.First), Big (Payloads (R))));

   function Bodies_Encode
     (Sections : Section_Array;
      Heaps    : Heap_Array;
      Records  : Record_Array;
      Items    : Item_Array;
      Opaques  : Opaque_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Ext      : Byte_Array;
      Ext_At   : U32_Array;
      Ext_Len  : U32_Array;
      Heap_Dev : U32_Array;
      SR       : U32_Array;
      Payloads : U32_Array;
      B        : Byte_Array) return Boolean
   is
     (Sections'First = 0 and then Heaps'First = 0 and then Records'First = 0 and then Items'First = 0
       and then Opaques'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Ext'First = 0
       and then Ext_At'First = 0 and then Ext_Len'First = 0 and then Heap_Dev'First = 0 and then SR'First = 0
       and then Payloads'First = 0 and then B'First = 0 and then Sections'Length <= Ext_At'Length
       and then Sections'Length <= Ext_Len'Length
      and then Sections'Length <= SR'Length and then Sections'Length <= Payloads'Length
      and then Heaps_Indexed (Devs, Heap_Dev, Heaps'Length)
      and then (for all R in Sections'Range =>
                  Body_Image
                    (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, SR, Payloads,
                     R, B)))
   with Ghost;

end Lw.Document_Spec;

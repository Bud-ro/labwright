with Lw.Rows;                use Lw.Rows;
with Lw.Rules;               use Lw.Rules;
with Lw.Octets;              use Lw.Octets;
with Lw.Container_Spec;      use Lw.Container_Spec;
with Lw.Container_Extended;  use Lw.Container_Extended;
with Lw.Container_Relabel;   use Lw.Container_Relabel;
with Lw.Document_Spec;       use Lw.Document_Spec;
with Lw.Document_Determined; use Lw.Document_Determined;
with Lw.Heap_Stream;         use Lw.Heap_Stream;
with Lw.Types;

package Lw.Document_Round_Trip with
  Pure,
  Ghost,
  Always_Terminates
is

   procedure Extends_Trans
     (Devs1 : Deviation_Table; Pool1 : Bytes; Devs2 : Deviation_Table; Pool2 : Bytes; Devs3 : Deviation_Table;
      Pool3 : Bytes)
   with
     Pre  => Extends (Devs1, Pool1, Devs2, Pool2) and then Extends (Devs2, Pool2, Devs3, Pool3),
     Post => Extends (Devs1, Pool1, Devs3, Pool3);

   function Appends (Devs1 : Deviation_Table; Pool1 : Bytes; Devs2 : Deviation_Table; Pool2 : Bytes; R : Deviation_Rule)
     return Boolean
   is
     (Devs1'Length <= Devs2'Length and then Pool1'Length <= Pool2'Length
      and then (for all D in Devs1'Range => Devs2 (D) = Devs1 (D))
      and then (for all D in Big (Devs1'Length) .. Big (Devs2'Length) - 1 => Devs2 (D).Rule = Code (R))
      and then (for all I in Pool1'Range => Pool2 (I) = Pool1 (I)));

   procedure Appends_Extend
     (Devs1 : Deviation_Table; Pool1 : Bytes; Devs2 : Deviation_Table; Pool2 : Bytes; R : Deviation_Rule)
   with
     Pre  => Appends (Devs1, Pool1, Devs2, Pool2, R)
       and then R not in File_Rule | Section_Gap | Descriptor_Word8 | Descriptor_Word16,
     Post => Extends (Devs1, Pool1, Devs2, Pool2);

   procedure Frame_Extends
     (Devs1 : Deviation_Table; Count1 : Big; Pool1 : Bytes; Len1 : Big; Devs2 : Deviation_Table; Count2 : Big;
      Pool2 : Bytes; Len2 : Big)
   with
     Pre  => Count1 in 0 .. Devs1'Length and then Count2 in Count1 .. Count1 + 1 and then Count2 <= Devs2'Length
       and then Len1 in 0 .. Pool1'Length and then Len2 in Len1 .. Pool2'Length
       and then (for all X in 0 .. Count1 - 1 => Devs2 (X) = Devs1 (X))
       and then (if Count2 > Count1 then Devs2 (Count1).Rule = Code (Heap_Length))
       and then (for all X in 0 .. Len1 - 1 => Pool2 (X) = Pool1 (X)),
     Post => Extends (Devs1 (0 .. Count1 - 1), Pool1 (0 .. Len1 - 1), Devs2 (0 .. Count2 - 1), Pool2 (0 .. Len2 - 1));

   procedure Convert_Extends
     (Devs1 : Deviation_Table; Count1 : Big; Devs2 : Deviation_Table; Count2 : Big; Pool : Bytes; Len : Big)
   with
     Pre  => Lw.Types.Type_Rows_Added (Devs1, Devs2, Count1, Count2) and then Len in 0 .. Pool'Length,
     Post => Extends (Devs1 (0 .. Count1 - 1), Pool (0 .. Len - 1), Devs2 (0 .. Count2 - 1), Pool (0 .. Len - 1));

   procedure Heap_Read
     (Sections : Section_Table;
      Heaps    : Heap_Table;
      Records  : Record_Table;
      Items    : Item_Table;
      Opaques  : Opaque_Table;
      Devs     : Deviation_Table;
      Pool     : Bytes;
      Ext      : Bytes;
      Ext_At   : Words;
      Ext_Len  : Words;
      Heap_Dev : Words;
      SR       : Words;
      Lens     : Words;
      R        : Big;
      Content  : Bytes;
      X        : Bytes)
   with
     Pre  => R in Sections'Range and then R in Ext_At'Range and then R in Ext_Len'Range and then R in SR'Range
       and then R in Lens'Range and then Ext_Len (R) = None and then Sections (R).Body_Table = Code (T_Heap)
       and then Big (Sections (R).Head) < Heaps'Length and then Big (Sections (R).Head) < Heap_Dev'Length
       and then Heap_Encodes
                  (Records, Big (Heaps (Big (Sections (R).Head)).Records_First),
                   Big (Heaps (Big (Sections (R).Head)).Records_First)
                   + Big (Heaps (Big (Sections (R).Head)).Records_Count),
                   Items, Pool, Heap_Dev (Big (Sections (R).Head)) /= None,
                   Dev_Span (Devs, Heap_Dev (Big (Sections (R).Head))), Heaps (Big (Sections (R).Head)).Tail,
                   Content, 0, Content'Length)
       and then Big (Lens (R)) = Content'Length and then Slot (SR, R) <= U32_Last
       and then Fits (X'Length, Slot (SR, R), Content'Length)
       and then Same (X, Slot (SR, R), Content, 0, Content'Length),
     Post => Body_Image
               (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, SR, Lens, R, X);

   procedure Round_Trip
     (File          : Rows.File_Row;
      Read_Sections : Section_Table;
      Read_Devs     : Deviation_Table;
      Read_Pool     : Bytes;
      Read_Files    : File_Devs;
      Read_Gap      : Words;
      Read_W8       : Words;
      Read_W16      : Words;
      Read_Order    : Words;
      Read_Names    : Words;
      Read_Firsts   : Words;
      Read_Rels     : Words;
      Stored_Len    : Words;
      Read_Off      : Words;
      Read_Frame    : Frame;
      Read_Heap_Dev : Words;
      X             : Bytes;
      Sections      : Section_Table;
      Devs          : Deviation_Table;
      Pool          : Bytes;
      Heaps         : Heap_Table;
      Records       : Record_Table;
      Items         : Item_Table;
      Opaques       : Opaque_Table;
      Ext           : Bytes;
      Ext_At        : Words;
      Ext_Len       : Words;
      Files         : File_Devs;
      Gap           : Words;
      W8            : Words;
      W16           : Words;
      Order         : Words;
      By_Name       : Words;
      Firsts        : Words;
      Sec_Rels      : Words;
      Payloads      : Words;
      Off           : Words;
      F             : Frame;
      Heap_Dev      : Words;
      Y             : Bytes)
   with
     Pre  => Container_Encodes
               (File, Read_Sections, Read_Devs, Read_Pool, Read_Files, Read_Gap, Read_W8, Read_W16, Read_Order,
                Read_Names, Read_Firsts, Read_Rels, Stored_Len, Read_Off, Read_Frame, X)
       and then Layout_Kept (Read_Sections, Sections)
       and then Extends (Read_Devs, Read_Pool, Devs, Pool)
       and then Bodies_Encode
                  (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Read_Heap_Dev,
                   Read_Rels, Stored_Len, X)
       and then Typed_Agree (Sections, Ext_Len, Read_Rels, Stored_Len, X, Sec_Rels, Payloads, Y)
       and then Container_Encodes
                  (File, Sections, Devs, Pool, Files, Gap, W8, W16, Order, By_Name, Firsts, Sec_Rels, Payloads, Off, F,
                   Y)
       and then Bodies_Encode
                  (Sections, Heaps, Records, Items, Opaques, Devs, Pool, Ext, Ext_At, Ext_Len, Heap_Dev, Sec_Rels,
                   Payloads, Y),
     Post => Y = X;

end Lw.Document_Round_Trip;

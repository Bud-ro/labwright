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
     (Devs1 : Deviation_Array; Pool1 : Byte_Array; Devs2 : Deviation_Array; Pool2 : Byte_Array; Devs3 : Deviation_Array;
      Pool3 : Byte_Array)
   with
     Pre  => Devs1'First = 0 and then Pool1'First = 0 and then Devs2'First = 0 and then Devs3'First = 0
       and then Pool3'First = 0 and then Extends (Devs1, Pool1, Devs2, Pool2)
       and then Extends (Devs2, Pool2, Devs3, Pool3),
     Post => Extends (Devs1, Pool1, Devs3, Pool3);

   function Appends (Devs1 : Deviation_Array; Pool1 : Byte_Array; Devs2 : Deviation_Array; Pool2 : Byte_Array; R : Deviation_Rule)
     return Boolean
   is
     (Devs1'First = 0 and then Pool1'First = 0 and then Devs2'First = 0 and then Pool2'First = 0
       and then Devs1'Length <= Devs2'Length and then Pool1'Length <= Pool2'Length
      and then (for all D in Devs1'Range => Devs2 (D) = Devs1 (D))
      and then (for all D in Big (Devs1'Length) .. Big (Devs2'Length) - 1 => Devs2 (D).Rule = Code (R))
      and then (for all I in Pool1'Range => Pool2 (I) = Pool1 (I)));

   procedure Appends_Extend
     (Devs1 : Deviation_Array; Pool1 : Byte_Array; Devs2 : Deviation_Array; Pool2 : Byte_Array; R : Deviation_Rule)
   with
     Pre  => Devs1'First = 0 and then Pool1'First = 0 and then Devs2'First = 0 and then Pool2'First = 0
       and then Appends (Devs1, Pool1, Devs2, Pool2, R)
       and then R not in File_Rule | Section_Gap | Descriptor_Word8 | Descriptor_Word16,
     Post => Extends (Devs1, Pool1, Devs2, Pool2);

   procedure Frame_Extends
     (Devs1 : Deviation_Array; Count1 : Big; Pool1 : Byte_Array; Len1 : Big; Devs2 : Deviation_Array; Count2 : Big;
      Pool2 : Byte_Array; Len2 : Big)
   with
     Pre  => Devs1'First = 0 and then Pool1'First = 0 and then Devs2'First = 0 and then Pool2'First = 0
       and then Count1 in 0 .. Devs1'Length and then Count2 in Count1 .. Count1 + 1 and then Count2 <= Devs2'Length
       and then Len1 in 0 .. Pool1'Length and then Len2 in Len1 .. Pool2'Length
       and then (for all X in 0 .. Count1 - 1 => Devs2 (X) = Devs1 (X))
       and then (if Count2 > Count1 then Devs2 (Count1).Rule = Code (Heap_Length))
       and then (for all X in 0 .. Len1 - 1 => Pool2 (X) = Pool1 (X)),
     Post => Extends (Devs1 (0 .. Count1 - 1), Pool1 (0 .. Len1 - 1), Devs2 (0 .. Count2 - 1), Pool2 (0 .. Len2 - 1));

   procedure Convert_Extends
     (Devs1 : Deviation_Array; Count1 : Big; Devs2 : Deviation_Array; Count2 : Big; Pool : Byte_Array; Len : Big)
   with
     Pre  => Devs1'First = 0 and then Devs2'First = 0 and then Pool'First = 0
       and then Lw.Types.Type_Rows_Added (Devs1, Devs2, Count1, Count2) and then Len in 0 .. Pool'Length,
     Post => Extends (Devs1 (0 .. Count1 - 1), Pool (0 .. Len - 1), Devs2 (0 .. Count2 - 1), Pool (0 .. Len - 1));

   procedure Heap_Read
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
      Lens     : U32_Array;
      R        : Big;
      Content  : Byte_Array;
      X        : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Heaps'First = 0 and then Records'First = 0 and then Items'First = 0
       and then Opaques'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Ext'First = 0
       and then Ext_At'First = 0 and then Ext_Len'First = 0 and then Heap_Dev'First = 0 and then SR'First = 0
       and then Lens'First = 0 and then Content'First = 0 and then X'First = 0 and then R in Sections'Range
       and then R in Ext_At'Range and then R in Ext_Len'Range and then R in SR'Range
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
      Read_Sections : Section_Array;
      Read_Devs     : Deviation_Array;
      Read_Pool     : Byte_Array;
      Read_Files    : File_Devs;
      Read_Gap      : U32_Array;
      Read_W8       : U32_Array;
      Read_W16      : U32_Array;
      Read_Order    : U32_Array;
      Read_Names    : U32_Array;
      Read_Firsts   : U32_Array;
      Read_Rels     : U32_Array;
      Stored_Len    : U32_Array;
      Read_Off      : U32_Array;
      Read_Frame    : Frame;
      Read_Heap_Dev : U32_Array;
      X             : Byte_Array;
      Sections      : Section_Array;
      Devs          : Deviation_Array;
      Pool          : Byte_Array;
      Heaps         : Heap_Array;
      Records       : Record_Array;
      Items         : Item_Array;
      Opaques       : Opaque_Array;
      Ext           : Byte_Array;
      Ext_At        : U32_Array;
      Ext_Len       : U32_Array;
      Files         : File_Devs;
      Gap           : U32_Array;
      W8            : U32_Array;
      W16           : U32_Array;
      Order         : U32_Array;
      By_Name       : U32_Array;
      Firsts        : U32_Array;
      Sec_Rels      : U32_Array;
      Payloads      : U32_Array;
      Off           : U32_Array;
      F             : Frame;
      Heap_Dev      : U32_Array;
      Y             : Byte_Array)
   with
     Pre  => Read_Sections'First = 0 and then Read_Devs'First = 0 and then Read_Pool'First = 0
       and then Read_Gap'First = 0 and then Read_W8'First = 0 and then Read_W16'First = 0
       and then Read_Order'First = 0 and then Read_Names'First = 0 and then Read_Firsts'First = 0
       and then Read_Rels'First = 0 and then Stored_Len'First = 0 and then Read_Off'First = 0
       and then Read_Heap_Dev'First = 0 and then X'First = 0 and then Sections'First = 0 and then Devs'First = 0
       and then Pool'First = 0 and then Heaps'First = 0 and then Records'First = 0 and then Items'First = 0
       and then Opaques'First = 0 and then Ext'First = 0 and then Ext_At'First = 0 and then Ext_Len'First = 0
       and then Gap'First = 0 and then W8'First = 0 and then W16'First = 0 and then Order'First = 0
       and then By_Name'First = 0 and then Firsts'First = 0 and then Sec_Rels'First = 0 and then Payloads'First = 0
       and then Off'First = 0 and then Heap_Dev'First = 0 and then Y'First = 0 and then Container_Encodes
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

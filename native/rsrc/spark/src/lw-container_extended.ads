with Lw.Rows;           use Lw.Rows;
with Lw.Rules;          use Lw.Rules;
with Lw.Octets;         use Lw.Octets;
with Lw.Container_Spec; use Lw.Container_Spec;

package Lw.Container_Extended with
  Pure,
  Ghost,
  Always_Terminates
is

   function Container_Rule (Raw : U16) return Boolean is
     (Is_Rule (Raw)
      and then Of_Code (Raw) in File_Rule | Section_Gap | Descriptor_Word8 | Descriptor_Word16);

   function Extends (Devs1 : Deviation_Array; Pool1 : Byte_Array; Devs2 : Deviation_Array; Pool2 : Byte_Array) return Boolean is
     (Devs1'First = 0 and then Pool1'First = 0 and then Devs2'First = 0 and then Pool2'First = 0
       and then Devs1'Length <= Devs2'Length and then Pool1'Length <= Pool2'Length
      and then (for all D in Devs1'Range => Devs2 (D) = Devs1 (D))
      and then (for all D in Big (Devs1'Length) .. Big (Devs2'Length) - 1 => not Container_Rule (Devs2 (D).Rule))
      and then (for all I in Pool1'Range => Pool2 (I) = Pool1 (I)));

   procedure Match_Extended
     (Devs1 : Deviation_Array; Pool1 : Byte_Array; Devs2 : Deviation_Array; Pool2 : Byte_Array; R : Deviation_Rule;
      Row   : Big; V : U32)
   with
     Pre  => Devs1'First = 0 and then Pool1'First = 0 and then Devs2'First = 0 and then Pool2'First = 0
       and then Extends (Devs1, Pool1, Devs2, Pool2)
       and then R in File_Rule | Section_Gap | Descriptor_Word8 | Descriptor_Word16
       and then Last_Match (Devs1, R, Row, V) and then Dev_Fits (Devs1, Pool1, V) and then Dev_Sized (Devs1, R, V),
     Post => Last_Match (Devs2, R, Row, V) and then Dev_Fits (Devs2, Pool2, V) and then Dev_Sized (Devs2, R, V)
       and then Dev_Len (Devs2, V) = Dev_Len (Devs1, V);

   procedure Same_Extended (B : Byte_Array; At_Offset : Big; Pool1 : Byte_Array; Pool2 : Byte_Array; From : Big; Len : Big) with
     Pre  => B'First = 0 and then Pool1'First = 0 and then Pool2'First = 0 and then Pool1'Length <= Pool2'Length
       and then (for all I in Pool1'Range => Pool2 (I) = Pool1 (I))
       and then Fits (Pool1'Length, From, Len) and then Fits (B'Length, At_Offset, Len)
       and then Same (B, At_Offset, Pool1, From, Len),
     Post => Fits (Pool2'Length, From, Len) and then Same (B, At_Offset, Pool2, From, Len);

   procedure Bytes_Extended
     (Devs1 : Deviation_Array; Pool1 : Byte_Array; Devs2 : Deviation_Array; Pool2 : Byte_Array; V : U32; B : Byte_Array;
      At_Offset : Big)
   with
     Pre  => Devs1'First = 0 and then Pool1'First = 0 and then Devs2'First = 0 and then Pool2'First = 0
       and then B'First = 0 and then Extends (Devs1, Pool1, Devs2, Pool2)
       and then Dev_Bytes (Devs1, Pool1, V, B, At_Offset),
     Post => Dev_Bytes (Devs2, Pool2, V, B, At_Offset) and then Dev_Len (Devs2, V) = Dev_Len (Devs1, V);

   procedure Rows_Extended
     (Devs1 : Deviation_Array; Pool1 : Byte_Array; Devs2 : Deviation_Array; Pool2 : Byte_Array; R : Deviation_Rule;
      Idx   : U32_Array; N : Big)
   with
     Pre  => Devs1'First = 0 and then Pool1'First = 0 and then Devs2'First = 0 and then Pool2'First = 0
       and then Idx'First = 0 and then Extends (Devs1, Pool1, Devs2, Pool2)
       and then R in Section_Gap | Descriptor_Word8 | Descriptor_Word16
       and then Rows_Indexed (Devs1, Pool1, R, Idx, N),
     Post => Rows_Indexed (Devs2, Pool2, R, Idx, N)
       and then (for all S in 0 .. N - 1 => Dev_Len (Devs2, Idx (S)) = Dev_Len (Devs1, Idx (S)));

   procedure Files_Extended (Devs1 : Deviation_Array; Pool1 : Byte_Array; Devs2 : Deviation_Array; Pool2 : Byte_Array; Files : File_Devs)
   with
     Pre  => Devs1'First = 0 and then Pool1'First = 0 and then Devs2'First = 0 and then Pool2'First = 0
       and then Extends (Devs1, Pool1, Devs2, Pool2) and then Files_Indexed (Devs1, Pool1, Files),
     Post => Files_Indexed (Devs2, Pool2, Files)
       and then (for all R in File_Rule => Dev_Len (Devs2, Files (R)) = Dev_Len (Devs1, Files (R)));

   procedure Data_Extended
     (Sections : Section_Array;
      Devs1    : Deviation_Array;
      Pool1    : Byte_Array;
      Devs2    : Deviation_Array;
      Pool2    : Byte_Array;
      Order    : U32_Array;
      Gap      : U32_Array;
      SR       : U32_Array;
      Lens     : U32_Array;
      B        : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Devs1'First = 0 and then Pool1'First = 0 and then Devs2'First = 0
       and then Pool2'First = 0 and then Order'First = 0 and then Gap'First = 0 and then SR'First = 0
       and then Lens'First = 0 and then B'First = 0 and then Extends (Devs1, Pool1, Devs2, Pool2)
       and then Data_Ready (Sections, Order, Gap, SR, Lens)
       and then Data_Image (Sections, Devs1, Pool1, Order, Gap, SR, Lens, B),
     Post => Data_Image (Sections, Devs2, Pool2, Order, Gap, SR, Lens, B);

   procedure Descriptors_Extended
     (Sections : Section_Array;
      Devs1    : Deviation_Array;
      Pool1    : Byte_Array;
      Devs2    : Deviation_Array;
      Pool2    : Byte_Array;
      Word8    : U32_Array;
      Word16   : U32_Array;
      SR       : U32_Array;
      Off      : U32_Array;
      F        : Frame;
      B        : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Devs1'First = 0 and then Pool1'First = 0 and then Devs2'First = 0
       and then Pool2'First = 0 and then Word8'First = 0 and then Word16'First = 0 and then SR'First = 0
       and then Off'First = 0 and then B'First = 0 and then Extends (Devs1, Pool1, Devs2, Pool2)
       and then Framed (F, Sections'Length)
       and then Sections'Length <= Word8'Length and then Sections'Length <= Word16'Length
       and then Sections'Length <= SR'Length and then Sections'Length <= Off'Length
       and then Descriptors_Image (Sections, Devs1, Pool1, Word8, Word16, SR, Off, F, B),
     Post => Descriptors_Image (Sections, Devs2, Pool2, Word8, Word16, SR, Off, F, B);

   procedure Names_Extended
     (Sections : Section_Array;
      Devs1    : Deviation_Array;
      Pool1    : Byte_Array;
      Devs2    : Deviation_Array;
      Pool2    : Byte_Array;
      By_Name  : U32_Array;
      Off      : U32_Array;
      F        : Frame;
      B        : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Devs1'First = 0 and then Pool1'First = 0 and then Devs2'First = 0
       and then Pool2'First = 0 and then By_Name'First = 0 and then Off'First = 0 and then B'First = 0
       and then Extends (Devs1, Pool1, Devs2, Pool2) and then Framed (F, Sections'Length)
       and then Name_Inverse (Sections, By_Name, F.Named) and then Sections'Length <= Off'Length
       and then Names_Image (Sections, Pool1, By_Name, Off, F, B),
     Post => Names_Image (Sections, Pool2, By_Name, Off, F, B);

   procedure Header_Extended
     (File  : Rows.File_Row;
      Devs1 : Deviation_Array;
      Pool1 : Byte_Array;
      Devs2 : Deviation_Array;
      Pool2 : Byte_Array;
      Files : File_Devs;
      F     : Frame;
      N     : Big;
      B     : Byte_Array)
   with
     Pre  => Devs1'First = 0 and then Pool1'First = 0 and then Devs2'First = 0 and then Pool2'First = 0
       and then B'First = 0 and then Extends (Devs1, Pool1, Devs2, Pool2) and then Framed (F, N)
       and then Header_Image (File, Devs1, Pool1, Files, F, N, B)
       and then Info_Head_Image (Devs1, Pool1, Files, F, N, B)
       and then Trailer_Image (Devs1, Pool1, Files, F, N, B),
     Post => Header_Image (File, Devs2, Pool2, Files, F, N, B)
       and then Info_Head_Image (Devs2, Pool2, Files, F, N, B)
       and then Trailer_Image (Devs2, Pool2, Files, F, N, B);

   procedure Laid_Out_Extended
     (Sections : Section_Array;
      Devs1    : Deviation_Array;
      Pool1    : Byte_Array;
      Devs2    : Deviation_Array;
      Pool2    : Byte_Array;
      Files    : File_Devs;
      Gap      : U32_Array;
      Word8    : U32_Array;
      Word16   : U32_Array;
      Order    : U32_Array;
      By_Name  : U32_Array;
      Firsts   : U32_Array;
      SR       : U32_Array;
      Lens     : U32_Array;
      Off      : U32_Array;
      F        : Frame)
   with
     Pre  => Sections'First = 0 and then Devs1'First = 0 and then Pool1'First = 0 and then Devs2'First = 0
       and then Pool2'First = 0 and then Gap'First = 0 and then Word8'First = 0 and then Word16'First = 0
       and then Order'First = 0 and then By_Name'First = 0 and then Firsts'First = 0 and then SR'First = 0
       and then Lens'First = 0 and then Off'First = 0 and then Extends (Devs1, Pool1, Devs2, Pool2)
       and then Laid_Out (Sections, Devs1, Pool1, Files, Gap, Word8, Word16, Order, By_Name, Firsts, SR, Lens, Off, F),
     Post => Laid_Out (Sections, Devs2, Pool2, Files, Gap, Word8, Word16, Order, By_Name, Firsts, SR, Lens, Off, F);

   procedure Container_Extended
     (File     : Rows.File_Row;
      Sections : Section_Array;
      Devs1    : Deviation_Array;
      Pool1    : Byte_Array;
      Devs2    : Deviation_Array;
      Pool2    : Byte_Array;
      Files    : File_Devs;
      Gap      : U32_Array;
      Word8    : U32_Array;
      Word16   : U32_Array;
      Order    : U32_Array;
      By_Name  : U32_Array;
      Firsts   : U32_Array;
      SR       : U32_Array;
      Lens     : U32_Array;
      Off      : U32_Array;
      F        : Frame;
      B        : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Devs1'First = 0 and then Pool1'First = 0 and then Devs2'First = 0
       and then Pool2'First = 0 and then Gap'First = 0 and then Word8'First = 0 and then Word16'First = 0
       and then Order'First = 0 and then By_Name'First = 0 and then Firsts'First = 0 and then SR'First = 0
       and then Lens'First = 0 and then Off'First = 0 and then B'First = 0
       and then Extends (Devs1, Pool1, Devs2, Pool2)
       and then Container_Encodes
                  (File, Sections, Devs1, Pool1, Files, Gap, Word8, Word16, Order, By_Name, Firsts, SR, Lens, Off, F, B),
     Post => Container_Encodes
               (File, Sections, Devs2, Pool2, Files, Gap, Word8, Word16, Order, By_Name, Firsts, SR, Lens, Off, F, B);

end Lw.Container_Extended;

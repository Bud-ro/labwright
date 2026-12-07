with Lw.Rows;           use Lw.Rows;
with Lw.Rules;          use Lw.Rules;
with Lw.Octets;         use Lw.Octets;
with Lw.Container;      use Lw.Container;
with Lw.Container_Spec; use Lw.Container_Spec;

package Lw.Container_Determined with
  Pure,
  Ghost,
  Always_Terminates
is

   function Agree (B1 : Byte_Array; B2 : Byte_Array; Lo : Big; Hi : Big) return Boolean is
     (B1'First = 0 and then B2'First = 0 and then (for all I in Lo .. Hi - 1 => B1 (I) = B2 (I)))
   with Pre => 0 <= Lo and then Lo <= Hi and then Hi <= B1'Length and then Hi <= B2'Length;

   procedure Word_Agree (B1 : Byte_Array; B2 : Byte_Array; At_Offset : Big; Value : U32) with
     Pre  => B1'First = 0 and then B2'First = 0 and then Word_Bytes (B1, At_Offset, Value)
       and then Word_Bytes (B2, At_Offset, Value),
     Post => At_Offset >= 0 and then At_Offset + Word <= B1'Length and then At_Offset + Word <= B2'Length
       and then Agree (B1, B2, At_Offset, At_Offset + Word);

   procedure Dev_Agree (Devs : Deviation_Array; Pool : Byte_Array; V : U32; B1 : Byte_Array; B2 : Byte_Array; At_Offset : Big) with
     Pre  => Devs'First = 0 and then B1'First = 0 and then B2'First = 0
       and then Dev_Bytes (Devs, Pool, V, B1, At_Offset) and then Dev_Bytes (Devs, Pool, V, B2, At_Offset),
     Post => At_Offset >= 0 and then At_Offset + Dev_Len (Devs, V) <= B1'Length
       and then At_Offset + Dev_Len (Devs, V) <= B2'Length
       and then Agree (B1, B2, At_Offset, At_Offset + Dev_Len (Devs, V));

   procedure Source_Agree (B1 : Byte_Array; B2 : Byte_Array; At_Offset : Big; Src : Byte_Array; From : Big; Len : Big) with
     Pre  => B1'First = 0 and then B2'First = 0 and then Fits (B1'Length, At_Offset, Len)
       and then Fits (B2'Length, At_Offset, Len)
       and then Fits (Src'Length, From, Len)
       and then Same (B1, At_Offset, Src, From, Len) and then Same (B2, At_Offset, Src, From, Len),
     Post => Agree (B1, B2, At_Offset, At_Offset + Len);

   procedure Zero_Agree (B1 : Byte_Array; B2 : Byte_Array; At_Offset : Big; Len : Big) with
     Pre  => B1'First = 0 and then B2'First = 0 and then Fits (B1'Length, At_Offset, Len)
       and then Fits (B2'Length, At_Offset, Len)
       and then All_Zero (B1, At_Offset, Len) and then All_Zero (B2, At_Offset, Len),
     Post => Agree (B1, B2, At_Offset, At_Offset + Len);

   procedure Copy_Agree (B1 : Byte_Array; B2 : Byte_Array; At_Offset : Big; Len : Big) with
     Pre  => B1'First = 0 and then B2'First = 0 and then Fits (B1'Length, At_Offset, Len)
       and then Fits (B2'Length, At_Offset, Len)
       and then Len <= B1'Length and then Len <= B2'Length
       and then Same (B1, At_Offset, B1, 0, Len) and then Same (B2, At_Offset, B2, 0, Len)
       and then Agree (B1, B2, 0, Len),
     Post => Agree (B1, B2, At_Offset, At_Offset + Len);

   procedure Optional_Agree
     (Devs : Deviation_Array; Pool : Byte_Array; V : U32; B1 : Byte_Array; B2 : Byte_Array; At_Offset : Big)
   with
     Pre  => Devs'First = 0 and then B1'First = 0 and then B2'First = 0
       and then (V = None or else Dev_Len (Devs, V) = Word)
       and then Optional_Word (Devs, Pool, V, B1, At_Offset) and then Optional_Word (Devs, Pool, V, B2, At_Offset),
     Post => At_Offset >= 0 and then At_Offset + Word <= B1'Length and then At_Offset + Word <= B2'Length
       and then Agree (B1, B2, At_Offset, At_Offset + Word);

   procedure Match_Same (Devs : Deviation_Array; R : Deviation_Rule; Row : Big; V1 : U32; V2 : U32) with
     Pre  => Last_Match (Devs, R, Row, V1) and then Last_Match (Devs, R, Row, V2),
     Post => V1 = V2;

   procedure Files_Same (Devs : Deviation_Array; Pool : Byte_Array; Files1 : File_Devs; Files2 : File_Devs) with
     Pre  => Devs'First = 0 and then Pool'First = 0 and then Files_Indexed (Devs, Pool, Files1)
       and then Files_Indexed (Devs, Pool, Files2),
     Post => Files1 = Files2;

   procedure Rows_Same (Devs : Deviation_Array; Pool : Byte_Array; R : Deviation_Rule; I1 : U32_Array; I2 : U32_Array; N : Big)
   with
     Pre  => Devs'First = 0 and then Pool'First = 0 and then I1'First = 0 and then I2'First = 0
       and then Rows_Indexed (Devs, Pool, R, I1, N) and then Rows_Indexed (Devs, Pool, R, I2, N),
     Post => (for all S in 0 .. N - 1 => I1 (S) = I2 (S));

   procedure Orders_Same (Sections : Section_Array; O1 : U32_Array; O2 : U32_Array) with
     Pre  => Sections'First = 0 and then O1'First = 0 and then O2'First = 0 and then Data_Inverse (Sections, O1)
       and then Data_Inverse (Sections, O2),
     Post => (for all K in 0 .. Big (Sections'Length) - 1 => O1 (K) = O2 (K));

   procedure Names_Same (Sections : Section_Array; B1 : U32_Array; N1 : Big; B2 : U32_Array; N2 : Big) with
     Pre  => Sections'First = 0 and then B1'First = 0 and then B2'First = 0 and then Name_Inverse (Sections, B1, N1)
       and then Name_Inverse (Sections, B2, N2),
     Post => N1 = N2 and then (for all K in 0 .. N1 - 1 => B1 (K) = B2 (K));

   procedure Chain_Same
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      O1       : U32_Array;
      O2       : U32_Array;
      Gap1     : U32_Array;
      Gap2     : U32_Array;
      SR1      : U32_Array;
      SR2      : U32_Array;
      Lens1    : U32_Array;
      Lens2    : U32_Array;
      Lead     : Big;
      Info1    : Big;
      Info2    : Big)
   with
     Pre  => Sections'First = 0 and then Devs'First = 0 and then O1'First = 0 and then O2'First = 0
       and then Gap1'First = 0 and then Gap2'First = 0 and then SR1'First = 0 and then SR2'First = 0
       and then Lens1'First = 0 and then Lens2'First = 0 and then Data_Ready (Sections, O1, Gap1, SR1, Lens1)
       and then Data_Ready (Sections, O2, Gap2, SR2, Lens2)
       and then Data_Chain (Sections, Devs, O1, Gap1, SR1, Lens1, Lead, Info1)
       and then Data_Chain (Sections, Devs, O2, Gap2, SR2, Lens2, Lead, Info2)
       and then (for all K in 0 .. Big (Sections'Length) - 1 => O1 (K) = O2 (K))
       and then (for all R in Sections'Range => Gap1 (R) = Gap2 (R) and then Lens1 (R) = Lens2 (R)),
     Post => Info1 = Info2 and then (for all R in Sections'Range => SR1 (R) = SR2 (R));

   procedure Offsets_Same
     (Sections : Section_Array;
      B1       : U32_Array;
      B2       : U32_Array;
      Named    : Big;
      Off1     : U32_Array;
      Off2     : U32_Array;
      Len1     : Big;
      Len2     : Big)
   with
     Pre  => Sections'First = 0 and then B1'First = 0 and then B2'First = 0 and then Off1'First = 0
       and then Off2'First = 0 and then Name_Inverse (Sections, B1, Named) and then Name_Inverse (Sections, B2, Named)
       and then Sections'Length <= Off1'Length and then Sections'Length <= Off2'Length
       and then Names_Chain (Sections, B1, Off1, Named, Len1) and then Names_Chain (Sections, B2, Off2, Named, Len2)
       and then (for all K in 0 .. Named - 1 => B1 (K) = B2 (K)),
     Post => Len1 = Len2 and then (for all R in Sections'Range => Off1 (R) = Off2 (R));

   procedure Step_Same (Sections : Section_Array; F1 : U32_Array; N1 : Big; F2 : U32_Array; N2 : Big; M : Big) with
     Pre  => Sections'First = 0 and then F1'First = 0 and then F2'First = 0 and then Blocks_Of (Sections, F1, N1)
       and then Blocks_Of (Sections, F2, N2) and then M in 0 .. N1 - 1
       and then M < N2 and then F1 (M) = F2 (M),
     Post => F1 (M + 1) = F2 (M + 1);

   procedure Blocks_Same (Sections : Section_Array; F1 : U32_Array; N1 : Big; F2 : U32_Array; N2 : Big) with
     Pre  => Sections'First = 0 and then F1'First = 0 and then F2'First = 0 and then Blocks_Of (Sections, F1, N1)
       and then Blocks_Of (Sections, F2, N2),
     Post => N1 = N2 and then (for all Bk in 0 .. N1 => F1 (Bk) = F2 (Bk));

   procedure Layout_Same
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Files1   : File_Devs;
      Gap1     : U32_Array;
      W8_1     : U32_Array;
      W16_1    : U32_Array;
      Order1   : U32_Array;
      By_Name1 : U32_Array;
      Firsts1  : U32_Array;
      SR1      : U32_Array;
      Lens1    : U32_Array;
      Off1     : U32_Array;
      F1       : Frame;
      Files2   : File_Devs;
      Gap2     : U32_Array;
      W8_2     : U32_Array;
      W16_2    : U32_Array;
      Order2   : U32_Array;
      By_Name2 : U32_Array;
      Firsts2  : U32_Array;
      SR2      : U32_Array;
      Lens2    : U32_Array;
      Off2     : U32_Array;
      F2       : Frame)
   with
     Pre  => Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Gap1'First = 0
       and then W8_1'First = 0 and then W16_1'First = 0 and then Order1'First = 0 and then By_Name1'First = 0
       and then Firsts1'First = 0 and then SR1'First = 0 and then Lens1'First = 0 and then Off1'First = 0
       and then Gap2'First = 0 and then W8_2'First = 0 and then W16_2'First = 0 and then Order2'First = 0
       and then By_Name2'First = 0 and then Firsts2'First = 0 and then SR2'First = 0 and then Lens2'First = 0
       and then Off2'First = 0
       and then Laid_Out (Sections, Devs, Pool, Files1, Gap1, W8_1, W16_1, Order1, By_Name1, Firsts1, SR1, Lens1, Off1, F1)
       and then Laid_Out (Sections, Devs, Pool, Files2, Gap2, W8_2, W16_2, Order2, By_Name2, Firsts2, SR2, Lens2, Off2, F2)
       and then (for all R in Sections'Range => Lens1 (R) = Lens2 (R)),
     Post => Files1 = Files2 and then F1 = F2
       and then (for all R in Sections'Range =>
                   Gap1 (R) = Gap2 (R) and then W8_1 (R) = W8_2 (R) and then W16_1 (R) = W16_2 (R)
                   and then Order1 (R) = Order2 (R) and then SR1 (R) = SR2 (R) and then Off1 (R) = Off2 (R))
       and then (for all K in 0 .. F1.Named - 1 => By_Name1 (K) = By_Name2 (K))
       and then (for all Bk in 0 .. F1.Blocks => Firsts1 (Bk) = Firsts2 (Bk));

   procedure Header_Agree
     (File : Rows.File_Row; Devs : Deviation_Array; Pool : Byte_Array; Files : File_Devs; F : Frame; N : Big;
      B1   : Byte_Array; B2 : Byte_Array)
   with
     Pre  => Devs'First = 0 and then Pool'First = 0 and then B1'First = 0 and then B2'First = 0 and then Framed (F, N)
       and then Files_Indexed (Devs, Pool, Files)
       and then F.Lead = (if Files (Data_Lead) = None then 0 else Dev_Len (Devs, Files (Data_Lead)))
       and then Header_Image (File, Devs, Pool, Files, F, N, B1) and then Header_Image (File, Devs, Pool, Files, F, N, B2)
       and then Data_Offset + F.Lead <= B1'Length and then Data_Offset + F.Lead <= B2'Length,
     Post => Agree (B1, B2, 0, Data_Offset + F.Lead);

   procedure Body_Of
     (Sections : Section_Array; SR : U32_Array; Lens : U32_Array; Src : Byte_Array; Src_At : U32_Array; B : Byte_Array; R : Big)
   with
     Pre  => SR'First = 0 and then Lens'First = 0 and then Src'First = 0 and then Src_At'First = 0
       and then B'First = 0 and then Bodies_At (Sections, SR, Lens, Src, Src_At, B)
       and then R in 0 .. Big (Sections'Length) - 1,
     Post => R in SR'Range and then R in Lens'Range and then R in Src_At'Range
       and then Fits (B'Length, Start_Of (SR, R) + Word, Big (Lens (R)))
       and then Fits (Src'Length, Big (Src_At (R)), Big (Lens (R)))
       and then Same (B, Start_Of (SR, R) + Word, Src, Big (Src_At (R)), Big (Lens (R)));

   procedure Section_Agree
     (Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Gap      : U32_Array;
      SR       : U32_Array;
      Lens     : U32_Array;
      R        : Big;
      Src      : Byte_Array;
      Src_At   : U32_Array;
      B1       : Byte_Array;
      B2       : Byte_Array)
   with
     Pre  => Devs'First = 0 and then Gap'First = 0 and then SR'First = 0 and then Lens'First = 0
       and then Src_At'First = 0 and then B1'First = 0 and then B2'First = 0 and then R in SR'Range
       and then R in Lens'Range and then R in Gap'Range and then R in Src_At'Range
       and then Word_Bytes (B1, Start_Of (SR, R), Lens (R)) and then Word_Bytes (B2, Start_Of (SR, R), Lens (R))
       and then Gap_Image (Devs, Pool, Gap, SR, Lens, R, B1) and then Gap_Image (Devs, Pool, Gap, SR, Lens, R, B2)
       and then Fits (B1'Length, Start_Of (SR, R) + Word, Big (Lens (R)))
       and then Fits (B2'Length, Start_Of (SR, R) + Word, Big (Lens (R)))
       and then Fits (Src'Length, Big (Src_At (R)), Big (Lens (R)))
       and then Same (B1, Start_Of (SR, R) + Word, Src, Big (Src_At (R)), Big (Lens (R)))
       and then Same (B2, Start_Of (SR, R) + Word, Src, Big (Src_At (R)), Big (Lens (R))),
     Post => End_Of (SR, Lens, R) + Gap_Of (Devs, Gap, SR, Lens, R) <= B1'Length
       and then End_Of (SR, Lens, R) + Gap_Of (Devs, Gap, SR, Lens, R) <= B2'Length
       and then Agree (B1, B2, Start_Of (SR, R), End_Of (SR, Lens, R) + Gap_Of (Devs, Gap, SR, Lens, R));

   procedure Data_Agree
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Order    : U32_Array;
      Gap      : U32_Array;
      SR       : U32_Array;
      Lens     : U32_Array;
      Lead     : Big;
      Info     : Big;
      Src      : Byte_Array;
      Src_At   : U32_Array;
      B1       : Byte_Array;
      B2       : Byte_Array)
   with
     Pre  => Devs'First = 0 and then Pool'First = 0 and then Order'First = 0 and then Gap'First = 0
       and then SR'First = 0 and then Lens'First = 0 and then Src'First = 0 and then Src_At'First = 0
       and then B1'First = 0 and then B2'First = 0 and then Data_Ready (Sections, Order, Gap, SR, Lens)
       and then Lead in 0 .. U32_Last
       and then Data_Chain (Sections, Devs, Order, Gap, SR, Lens, Lead, Info)
       and then Data_Image (Sections, Devs, Pool, Order, Gap, SR, Lens, B1)
       and then Data_Image (Sections, Devs, Pool, Order, Gap, SR, Lens, B2)
       and then Bodies_At (Sections, SR, Lens, Src, Src_At, B1) and then Bodies_At (Sections, SR, Lens, Src, Src_At, B2)
       and then Data_Offset + Lead <= B1'Length and then Data_Offset + Lead <= B2'Length,
     Post => Info <= B1'Length and then Info <= B2'Length and then Data_Offset + Lead <= Info
       and then Agree (B1, B2, Data_Offset + Lead, Info);

   procedure Info_Head_Agree
     (Devs : Deviation_Array; Pool : Byte_Array; Files : File_Devs; F : Frame; N : Big; B1 : Byte_Array; B2 : Byte_Array)
   with
     Pre  => Devs'First = 0 and then Pool'First = 0 and then B1'First = 0 and then B2'First = 0 and then Framed (F, N)
       and then Files_Indexed (Devs, Pool, Files)
       and then Info_Head_Image (Devs, Pool, Files, F, N, B1) and then Info_Head_Image (Devs, Pool, Files, F, N, B2)
       and then F.Info + Entries <= B1'Length and then F.Info + Entries <= B2'Length
       and then Container.Header_Len <= B1'Length and then Container.Header_Len <= B2'Length
       and then Agree (B1, B2, 0, Container.Header_Len),
     Post => Agree (B1, B2, F.Info, F.Info + Entries);

   procedure Entries_Agree (Sections : Section_Array; Firsts : U32_Array; F : Frame; B1 : Byte_Array; B2 : Byte_Array) with
     Pre  => Sections'First = 0 and then Firsts'First = 0 and then B1'First = 0 and then B2'First = 0
       and then Framed (F, Sections'Length) and then Blocks_Of (Sections, Firsts, F.Blocks)
       and then Entries_Image (Sections, Firsts, F, B1) and then Entries_Image (Sections, Firsts, F, B2)
       and then F.Info + Desc_Rel (F) <= B1'Length and then F.Info + Desc_Rel (F) <= B2'Length,
     Post => Agree (B1, B2, F.Info + Entries, F.Info + Desc_Rel (F));

   procedure Descriptors_Agree
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Word8    : U32_Array;
      Word16   : U32_Array;
      SR       : U32_Array;
      Off      : U32_Array;
      F        : Frame;
      B1       : Byte_Array;
      B2       : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Word8'First = 0
       and then Word16'First = 0 and then SR'First = 0 and then Off'First = 0 and then B1'First = 0
       and then B2'First = 0 and then Framed (F, Sections'Length) and then Sections'Length <= SR'Length
       and then Sections'Length <= Off'Length
       and then Rows_Indexed (Devs, Pool, Descriptor_Word8, Word8, Sections'Length)
       and then Rows_Indexed (Devs, Pool, Descriptor_Word16, Word16, Sections'Length)
       and then Descriptors_Image (Sections, Devs, Pool, Word8, Word16, SR, Off, F, B1)
       and then Descriptors_Image (Sections, Devs, Pool, Word8, Word16, SR, Off, F, B2)
       and then F.Info + Names_Rel (F, Sections'Length) <= B1'Length
       and then F.Info + Names_Rel (F, Sections'Length) <= B2'Length,
     Post => Agree (B1, B2, F.Info + Desc_Rel (F), F.Info + Names_Rel (F, Sections'Length));

   procedure Names_Agree
     (Sections : Section_Array; Pool : Byte_Array; By_Name : U32_Array; Off : U32_Array; F : Frame; B1 : Byte_Array; B2 : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Pool'First = 0 and then By_Name'First = 0 and then Off'First = 0
       and then B1'First = 0 and then B2'First = 0 and then Framed (F, Sections'Length)
       and then Name_Inverse (Sections, By_Name, F.Named)
       and then Sections'Length <= Off'Length
       and then Names_Chain (Sections, By_Name, Off, F.Named, F.Names_Len)
       and then Names_Image (Sections, Pool, By_Name, Off, F, B1)
       and then Names_Image (Sections, Pool, By_Name, Off, F, B2)
       and then F.Info + Info_Size (F, Sections'Length) <= B1'Length
       and then F.Info + Info_Size (F, Sections'Length) <= B2'Length,
     Post => Agree (B1, B2, F.Info + Names_Rel (F, Sections'Length), F.Info + Info_Size (F, Sections'Length));

   procedure Trailer_Agree
     (Devs : Deviation_Array; Pool : Byte_Array; Files : File_Devs; F : Frame; N : Big; B1 : Byte_Array; B2 : Byte_Array)
   with
     Pre  => Devs'First = 0 and then B1'First = 0 and then B2'First = 0 and then Framed (F, N)
       and then Files_Indexed (Devs, Pool, Files)
       and then F.Trailing = (if Files (Trailing_Bytes) = None then 0 else Dev_Len (Devs, Files (Trailing_Bytes)))
       and then Trailer_Image (Devs, Pool, Files, F, N, B1) and then Trailer_Image (Devs, Pool, Files, F, N, B2)
       and then B1'Length = Total (F, N) and then B2'Length = Total (F, N),
     Post => Agree (B1, B2, F.Info + Info_Size (F, N), Total (F, N));

   procedure Image_Same
     (File     : Rows.File_Row;
      Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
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
      Src      : Byte_Array;
      Src_At   : U32_Array;
      B1       : Byte_Array;
      B2       : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Gap'First = 0
       and then Word8'First = 0 and then Word16'First = 0 and then Order'First = 0 and then By_Name'First = 0
       and then Firsts'First = 0 and then SR'First = 0 and then Lens'First = 0 and then Off'First = 0
       and then Src'First = 0 and then Src_At'First = 0 and then B1'First = 0 and then B2'First = 0
       and then Container_Encodes
               (File, Sections, Devs, Pool, Files, Gap, Word8, Word16, Order, By_Name, Firsts, SR, Lens, Off, F, B1)
       and then Container_Encodes
                  (File, Sections, Devs, Pool, Files, Gap, Word8, Word16, Order, By_Name, Firsts, SR, Lens, Off, F, B2)
       and then Bodies_At (Sections, SR, Lens, Src, Src_At, B1) and then Bodies_At (Sections, SR, Lens, Src, Src_At, B2),
     Post => B1 = B2;

   procedure Section_Transfer
     (Devs  : Deviation_Array;
      Pool  : Byte_Array;
      Gap1  : U32_Array;
      SR1   : U32_Array;
      Lens1 : U32_Array;
      Gap2  : U32_Array;
      SR2   : U32_Array;
      Lens2 : U32_Array;
      R     : Big;
      B     : Byte_Array)
   with
     Pre  => Devs'First = 0 and then Pool'First = 0 and then Gap1'First = 0 and then SR1'First = 0
       and then Lens1'First = 0 and then Gap2'First = 0 and then SR2'First = 0 and then Lens2'First = 0
       and then B'First = 0 and then R in Gap1'Range and then R in SR1'Range and then R in Lens1'Range
       and then R in Gap2'Range
       and then R in SR2'Range and then R in Lens2'Range
       and then Gap1 (R) = Gap2 (R) and then SR1 (R) = SR2 (R) and then Lens1 (R) = Lens2 (R)
       and then Section_Image (Devs, Pool, Gap2, SR2, Lens2, R, B),
     Post => Section_Image (Devs, Pool, Gap1, SR1, Lens1, R, B);

   procedure Data_Transfer
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      O1       : U32_Array;
      Gap1     : U32_Array;
      SR1      : U32_Array;
      Lens1    : U32_Array;
      O2       : U32_Array;
      Gap2     : U32_Array;
      SR2      : U32_Array;
      Lens2    : U32_Array;
      B        : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then O1'First = 0
       and then Gap1'First = 0 and then SR1'First = 0 and then Lens1'First = 0 and then O2'First = 0
       and then Gap2'First = 0 and then SR2'First = 0 and then Lens2'First = 0 and then B'First = 0
       and then Data_Ready (Sections, O1, Gap1, SR1, Lens1) and then Data_Ready (Sections, O2, Gap2, SR2, Lens2)
       and then Data_Image (Sections, Devs, Pool, O2, Gap2, SR2, Lens2, B)
       and then (for all R in Sections'Range =>
                   O1 (R) = O2 (R) and then Gap1 (R) = Gap2 (R) and then SR1 (R) = SR2 (R)
                   and then Lens1 (R) = Lens2 (R)),
     Post => Data_Image (Sections, Devs, Pool, O1, Gap1, SR1, Lens1, B);

   procedure Entries_Transfer (Sections : Section_Array; F1 : U32_Array; F2 : U32_Array; F : Frame; B : Byte_Array) with
     Pre  => Sections'First = 0 and then F1'First = 0 and then F2'First = 0 and then B'First = 0
       and then Framed (F, Sections'Length) and then Blocks_Of (Sections, F1, F.Blocks)
       and then Blocks_Of (Sections, F2, F.Blocks) and then Entries_Image (Sections, F2, F, B)
       and then (for all Bk in 0 .. F.Blocks => F1 (Bk) = F2 (Bk)),
     Post => Entries_Image (Sections, F1, F, B);

   procedure Descriptors_Transfer
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      W8_1     : U32_Array;
      W16_1    : U32_Array;
      SR1      : U32_Array;
      Off1     : U32_Array;
      W8_2     : U32_Array;
      W16_2    : U32_Array;
      SR2      : U32_Array;
      Off2     : U32_Array;
      F        : Frame;
      B        : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then W8_1'First = 0
       and then W16_1'First = 0 and then SR1'First = 0 and then Off1'First = 0 and then W8_2'First = 0
       and then W16_2'First = 0 and then SR2'First = 0 and then Off2'First = 0 and then B'First = 0
       and then Framed (F, Sections'Length) and then Sections'Length <= W8_1'Length
       and then Sections'Length <= W16_1'Length and then Sections'Length <= SR1'Length
       and then Sections'Length <= Off1'Length and then Sections'Length <= W8_2'Length
       and then Sections'Length <= W16_2'Length and then Sections'Length <= SR2'Length
       and then Sections'Length <= Off2'Length
       and then Descriptors_Image (Sections, Devs, Pool, W8_2, W16_2, SR2, Off2, F, B)
       and then (for all R in Sections'Range =>
                   W8_1 (R) = W8_2 (R) and then W16_1 (R) = W16_2 (R) and then SR1 (R) = SR2 (R)
                   and then Off1 (R) = Off2 (R)),
     Post => Descriptors_Image (Sections, Devs, Pool, W8_1, W16_1, SR1, Off1, F, B);

   procedure Names_Transfer
     (Sections : Section_Array;
      Pool     : Byte_Array;
      By_Name1 : U32_Array;
      Off1     : U32_Array;
      By_Name2 : U32_Array;
      Off2     : U32_Array;
      F        : Frame;
      B        : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Pool'First = 0 and then By_Name1'First = 0 and then Off1'First = 0
       and then By_Name2'First = 0 and then Off2'First = 0 and then B'First = 0 and then Framed (F, Sections'Length)
       and then Name_Inverse (Sections, By_Name1, F.Named)
       and then Name_Inverse (Sections, By_Name2, F.Named) and then Sections'Length <= Off1'Length
       and then Sections'Length <= Off2'Length
       and then Names_Image (Sections, Pool, By_Name2, Off2, F, B)
       and then (for all K in 0 .. F.Named - 1 => By_Name1 (K) = By_Name2 (K))
       and then (for all R in Sections'Range => Off1 (R) = Off2 (R)),
     Post => Names_Image (Sections, Pool, By_Name1, Off1, F, B);

   procedure Bodies_Transfer
     (Sections : Section_Array;
      SR1      : U32_Array;
      Lens1    : U32_Array;
      SR2      : U32_Array;
      Lens2    : U32_Array;
      Src      : Byte_Array;
      Src_At   : U32_Array;
      B        : Byte_Array)
   with
     Pre  => Sections'First = 0 and then SR1'First = 0 and then Lens1'First = 0 and then SR2'First = 0
       and then Lens2'First = 0 and then Src'First = 0 and then Src_At'First = 0 and then B'First = 0
       and then Bodies_At (Sections, SR2, Lens2, Src, Src_At, B) and then Sections'Length <= SR1'Length
       and then Sections'Length <= Lens1'Length
       and then (for all R in Sections'Range => SR1 (R) = SR2 (R) and then Lens1 (R) = Lens2 (R)),
     Post => Bodies_At (Sections, SR1, Lens1, Src, Src_At, B);

   procedure Container_Determined
     (File     : Rows.File_Row;
      Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Files1   : File_Devs;
      Gap1     : U32_Array;
      W8_1     : U32_Array;
      W16_1    : U32_Array;
      Order1   : U32_Array;
      By_Name1 : U32_Array;
      Firsts1  : U32_Array;
      SR1      : U32_Array;
      Lens1    : U32_Array;
      Off1     : U32_Array;
      F1       : Frame;
      B1       : Byte_Array;
      Files2   : File_Devs;
      Gap2     : U32_Array;
      W8_2     : U32_Array;
      W16_2    : U32_Array;
      Order2   : U32_Array;
      By_Name2 : U32_Array;
      Firsts2  : U32_Array;
      SR2      : U32_Array;
      Lens2    : U32_Array;
      Off2     : U32_Array;
      F2       : Frame;
      B2       : Byte_Array;
      Src      : Byte_Array;
      Src_At   : U32_Array)
   with
     Pre  => Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Gap1'First = 0
       and then W8_1'First = 0 and then W16_1'First = 0 and then Order1'First = 0 and then By_Name1'First = 0
       and then Firsts1'First = 0 and then SR1'First = 0 and then Lens1'First = 0 and then Off1'First = 0
       and then B1'First = 0 and then Gap2'First = 0 and then W8_2'First = 0 and then W16_2'First = 0
       and then Order2'First = 0 and then By_Name2'First = 0 and then Firsts2'First = 0 and then SR2'First = 0
       and then Lens2'First = 0 and then Off2'First = 0 and then B2'First = 0 and then Src'First = 0
       and then Src_At'First = 0 and then Container_Encodes
               (File, Sections, Devs, Pool, Files1, Gap1, W8_1, W16_1, Order1, By_Name1, Firsts1, SR1, Lens1, Off1, F1,
                B1)
       and then Container_Encodes
                  (File, Sections, Devs, Pool, Files2, Gap2, W8_2, W16_2, Order2, By_Name2, Firsts2, SR2, Lens2, Off2,
                   F2, B2)
       and then (for all R in Sections'Range => Lens1 (R) = Lens2 (R))
       and then Bodies_At (Sections, SR1, Lens1, Src, Src_At, B1)
       and then Bodies_At (Sections, SR2, Lens2, Src, Src_At, B2),
     Post => B1 = B2;

end Lw.Container_Determined;

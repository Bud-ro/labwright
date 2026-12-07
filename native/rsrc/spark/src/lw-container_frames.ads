with Lw.Rows;           use Lw.Rows;
with Lw.Rules;          use Lw.Rules;
with Lw.Octets;         use Lw.Octets;
with Lw.Container;      use Lw.Container;
with Lw.Cursor;         use Lw.Cursor;
with Lw.Container_Spec; use Lw.Container_Spec;

package Lw.Container_Frames with
  Pure,
  Ghost,
  Always_Terminates
is

   function Below (Before : Byte_Array; After : Byte_Array; P : Big) return Boolean is
     (Before'First = 0 and then After'First = 0 and then Before'Length = After'Length and then P in 0 .. After'Length
      and then (for all I in 0 .. P - 1 => After (I) = Before (I)));

   procedure Below_Join (B1 : Byte_Array; B2 : Byte_Array; B3 : Byte_Array; P : Big; Q : Big) with
     Pre  => B1'First = 0 and then B3'First = 0 and then Below (B1, B2, P) and then Below (B2, B3, Q) and then P <= Q,
     Post => Below (B1, B3, P);

   procedure Below_Less (B1 : Byte_Array; B2 : Byte_Array; P : Big; Q : Big) with
     Pre  => B1'First = 0 and then B2'First = 0 and then Below (B1, B2, Q) and then P in 0 .. Q,
     Post => Below (B1, B2, P);

   procedure Kept_Below (B1 : Byte_Array; B2 : Byte_Array; From : Big; To : Big) with
     Pre  => B1'First = 0 and then B2'First = 0 and then Kept (B1, B2, From, To) and then From in 0 .. B2'Length,
     Post => Below (B1, B2, From);

   procedure Word_Below (B1 : Byte_Array; B2 : Byte_Array; At_Offset : Big; Value : U32; P : Big) with
     Pre  => B2'First = 0 and then Word_Bytes (B1, At_Offset, Value) and then At_Offset + Word <= P
       and then Below (B1, B2, P),
     Post => Word_Bytes (B2, At_Offset, Value);

   procedure Dev_Below (Devs : Deviation_Array; Pool : Byte_Array; V : U32; At_Offset : Big; P : Big; B1 : Byte_Array; B2 : Byte_Array)
   with
     Pre  => Devs'First = 0 and then Pool'First = 0 and then B2'First = 0
       and then Dev_Bytes (Devs, Pool, V, B1, At_Offset) and then At_Offset + Dev_Len (Devs, V) <= P
       and then Below (B1, B2, P),
     Post => Dev_Bytes (Devs, Pool, V, B2, At_Offset);

   function Lead_Of (Devs : Deviation_Array; Files : File_Devs) return Big is
     (if Files (Data_Lead) = None then 0 else Dev_Len (Devs, Files (Data_Lead))) with
     Pre => Devs'First = 0;

   function Head_Image
     (File : Rows.File_Row; Devs : Deviation_Array; Pool : Byte_Array; Files : File_Devs; F : Frame; N : Big; B : Byte_Array)
     return Boolean
   is
     (Devs'First = 0 and then Pool'First = 0 and then B'First = 0 and then Fits (B'Length, 0, Container.Header_Len)
      and then (for all I in Magic'Range => B (I) = Magic (I))
      and then Half_Bytes (B, Format_At, File.Format)
      and then Word_Bytes (B, Kind_At, File.Kind)
      and then Word_Bytes (B, Creator_At, File.Creator)
      and then Word_Bytes (B, Info_Offset_At, U32 (F.Info))
      and then Word_Bytes (B, Info_Size_At, U32 (Info_Size (F, N)))
      and then Word_Bytes (B, Data_Offset_At, Data_Offset)
      and then (if Files (Data_Size) /= None then Dev_Bytes (Devs, Pool, Files (Data_Size), B, Data_Size_At)
                else Word_Bytes (B, Data_Size_At, U32 (F.Info - Data_Offset))))
   with Pre => Framed (F, N);

   procedure Head_Below
     (File : Rows.File_Row; Devs : Deviation_Array; Pool : Byte_Array; Files : File_Devs; F : Frame; N : Big;
      B1   : Byte_Array; B2 : Byte_Array)
   with
     Pre  => Devs'First = 0 and then Pool'First = 0 and then B2'First = 0 and then Framed (F, N)
       and then Files_Indexed (Devs, Pool, Files)
       and then Head_Image (File, Devs, Pool, Files, F, N, B1) and then Below (B1, B2, Data_Offset),
     Post => Head_Image (File, Devs, Pool, Files, F, N, B2);

   procedure Header_Below
     (File : Rows.File_Row; Devs : Deviation_Array; Pool : Byte_Array; Files : File_Devs; F : Frame; N : Big;
      B1   : Byte_Array; B2 : Byte_Array)
   with
     Pre  => Devs'First = 0 and then Pool'First = 0 and then B2'First = 0 and then Framed (F, N)
       and then Files_Indexed (Devs, Pool, Files) and then F.Lead = Lead_Of (Devs, Files)
       and then Header_Image (File, Devs, Pool, Files, F, N, B1) and then Below (B1, B2, Data_Offset + F.Lead),
     Post => Header_Image (File, Devs, Pool, Files, F, N, B2);

   function Section_End (Devs : Deviation_Array; Gap : U32_Array; SR : U32_Array; Lens : U32_Array; R : Big) return Big is
     (End_Of (SR, Lens, R) + Gap_Of (Devs, Gap, SR, Lens, R))
   with Pre => Devs'First = 0 and then Gap'First = 0 and then SR'First = 0 and then Lens'First = 0
     and then R in SR'Range and then R in Lens'Range and then R in Gap'Range;

   function Data_Upto
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Order    : U32_Array;
      Gap      : U32_Array;
      SR       : U32_Array;
      Lens     : U32_Array;
      K        : Big;
      P        : Big;
      B        : Byte_Array) return Boolean
   is
     (Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Order'First = 0
       and then Gap'First = 0 and then SR'First = 0 and then Lens'First = 0 and then B'First = 0
       and then K in 0 .. Sections'Length
      and then (for all J in 0 .. K - 1 =>
                  Section_End (Devs, Gap, SR, Lens, Big (Order (J))) <= P
                  and then Section_Image (Devs, Pool, Gap, SR, Lens, Big (Order (J)), B)))
   with Pre => Data_Ready (Sections, Order, Gap, SR, Lens);

   procedure Section_Below
     (Devs : Deviation_Array; Pool : Byte_Array; Gap : U32_Array; SR : U32_Array; Lens : U32_Array; R : Big; P : Big; B1 : Byte_Array;
      B2   : Byte_Array)
   with
     Pre  => Devs'First = 0 and then Pool'First = 0 and then Gap'First = 0 and then SR'First = 0
       and then Lens'First = 0 and then B2'First = 0 and then R in SR'Range and then R in Lens'Range
       and then R in Gap'Range
       and then Section_Image (Devs, Pool, Gap, SR, Lens, R, B1) and then Section_End (Devs, Gap, SR, Lens, R) <= P
       and then Below (B1, B2, P),
     Post => Section_Image (Devs, Pool, Gap, SR, Lens, R, B2);

   procedure Data_Below
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Order    : U32_Array;
      Gap      : U32_Array;
      SR       : U32_Array;
      Lens     : U32_Array;
      K        : Big;
      P        : Big;
      B1       : Byte_Array;
      B2       : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Order'First = 0
       and then Gap'First = 0 and then SR'First = 0 and then Lens'First = 0 and then B2'First = 0
       and then Data_Ready (Sections, Order, Gap, SR, Lens)
       and then Data_Upto (Sections, Devs, Pool, Order, Gap, SR, Lens, K, P, B1) and then Below (B1, B2, P),
     Post => Data_Upto (Sections, Devs, Pool, Order, Gap, SR, Lens, K, P, B2);

   procedure Info_Head_Below
     (Devs : Deviation_Array; Pool : Byte_Array; Files : File_Devs; F : Frame; N : Big; B1 : Byte_Array; B2 : Byte_Array)
   with
     Pre  => Devs'First = 0 and then Pool'First = 0 and then B2'First = 0 and then Framed (F, N)
       and then Files_Indexed (Devs, Pool, Files)
       and then Info_Head_Image (Devs, Pool, Files, F, N, B1) and then Below (B1, B2, F.Info + Entries),
     Post => Info_Head_Image (Devs, Pool, Files, F, N, B2);

   function Entries_Upto (Sections : Section_Array; Firsts : U32_Array; F : Frame; M : Big; B : Byte_Array) return Boolean is
     (Sections'First = 0 and then Firsts'First = 0 and then B'First = 0 and then M in 0 .. F.Blocks
      and then (for all Bk in 0 .. M - 1 =>
                  Word_Bytes (B, Entry_At (F, Bk) + Entry_Tag, Sections (Big (Firsts (Bk))).Tag)
                  and then Word_Bytes (B, Entry_At (F, Bk) + Entry_Count_Minus1, Firsts (Bk + 1) - Firsts (Bk) - 1)
                  and then Word_Bytes
                             (B, Entry_At (F, Bk) + Entry_Desc_Rel,
                              U32 (Desc_Rel (F) + Descriptor_Size * Big (Firsts (Bk)) - Block_List))))
   with Pre => Framed (F, Sections'Length) and then Blocks_Of (Sections, Firsts, F.Blocks);

   procedure Entries_Below (Sections : Section_Array; Firsts : U32_Array; F : Frame; M : Big; B1 : Byte_Array; B2 : Byte_Array) with
     Pre  => Sections'First = 0 and then Firsts'First = 0 and then B2'First = 0 and then Framed (F, Sections'Length)
       and then Blocks_Of (Sections, Firsts, F.Blocks)
       and then Entries_Upto (Sections, Firsts, F, M, B1) and then Below (B1, B2, Entry_At (F, M)),
     Post => Entries_Upto (Sections, Firsts, F, M, B2);

   procedure Entries_Snoc (Sections : Section_Array; Firsts : U32_Array; F : Frame; M : Big; B : Byte_Array) with
     Pre  => Sections'First = 0 and then Firsts'First = 0 and then B'First = 0 and then Framed (F, Sections'Length)
       and then Blocks_Of (Sections, Firsts, F.Blocks) and then M in 0 .. F.Blocks - 1
       and then Entries_Upto (Sections, Firsts, F, M, B)
       and then Firsts (M) < Firsts (M + 1) and then Big (Firsts (M + 1)) <= Sections'Length
       and then Word_Bytes (B, Entry_At (F, M) + Entry_Tag, Sections (Big (Firsts (M))).Tag)
       and then Word_Bytes (B, Entry_At (F, M) + Entry_Count_Minus1, Firsts (M + 1) - Firsts (M) - 1)
       and then Word_Bytes
                  (B, Entry_At (F, M) + Entry_Desc_Rel,
                   U32 (Desc_Rel (F) + Descriptor_Size * Big (Firsts (M)) - Block_List)),
     Post => Entries_Upto (Sections, Firsts, F, M + 1, B);

   function Descriptors_Upto
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Word8    : U32_Array;
      Word16   : U32_Array;
      SR       : U32_Array;
      Offsets  : U32_Array;
      F        : Frame;
      M        : Big;
      B        : Byte_Array) return Boolean
   is
     (Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Word8'First = 0
       and then Word16'First = 0 and then SR'First = 0 and then Offsets'First = 0 and then B'First = 0
       and then M in 0 .. Sections'Length
      and then (for all R in 0 .. M - 1 =>
                  Word_Bytes (B, Desc_At (F, R) + Descriptor_Id, U32'Mod (Sections (R).Id))
                  and then Word_Bytes (B, Desc_At (F, R) + Descriptor_Name_Offset, Offsets (R))
                  and then Optional_Word (Devs, Pool, Word8 (R), B, Desc_At (F, R) + Descriptor_Word8_At)
                  and then Word_Bytes (B, Desc_At (F, R) + Descriptor_Sec_Rel, SR (R))
                  and then Optional_Word (Devs, Pool, Word16 (R), B, Desc_At (F, R) + Descriptor_Word16_At)))
   with
     Pre => Framed (F, Sections'Length) and then Sections'Length <= Word8'Length
       and then Sections'Length <= Word16'Length and then Sections'Length <= SR'Length
       and then Sections'Length <= Offsets'Length;

   procedure Descriptor_Below
     (Devs : Deviation_Array; Pool : Byte_Array; V : U32; At_Offset : Big; P : Big; B1 : Byte_Array; B2 : Byte_Array)
   with
     Pre  => Devs'First = 0 and then Pool'First = 0 and then B2'First = 0
       and then (V = None or else Dev_Len (Devs, V) = Word) and then Optional_Word (Devs, Pool, V, B1, At_Offset)
       and then At_Offset + Word <= P and then Below (B1, B2, P),
     Post => Optional_Word (Devs, Pool, V, B2, At_Offset);

   procedure Descriptors_Below
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Word8    : U32_Array;
      Word16   : U32_Array;
      SR       : U32_Array;
      Offsets  : U32_Array;
      F        : Frame;
      M        : Big;
      B1       : Byte_Array;
      B2       : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Word8'First = 0
       and then Word16'First = 0 and then SR'First = 0 and then Offsets'First = 0 and then B2'First = 0
       and then Framed (F, Sections'Length) and then Sections'Length <= Word8'Length
       and then Sections'Length <= Word16'Length and then Sections'Length <= SR'Length
       and then Sections'Length <= Offsets'Length
       and then Rows_Indexed (Devs, Pool, Descriptor_Word8, Word8, Sections'Length)
       and then Rows_Indexed (Devs, Pool, Descriptor_Word16, Word16, Sections'Length)
       and then Descriptors_Upto (Sections, Devs, Pool, Word8, Word16, SR, Offsets, F, M, B1)
       and then Below (B1, B2, Desc_At (F, M)),
     Post => Descriptors_Upto (Sections, Devs, Pool, Word8, Word16, SR, Offsets, F, M, B2);

   procedure Descriptors_Snoc
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Word8    : U32_Array;
      Word16   : U32_Array;
      SR       : U32_Array;
      Offsets  : U32_Array;
      F        : Frame;
      M        : Big;
      B        : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Word8'First = 0
       and then Word16'First = 0 and then SR'First = 0 and then Offsets'First = 0 and then B'First = 0
       and then Framed (F, Sections'Length) and then Sections'Length <= Word8'Length
       and then Sections'Length <= Word16'Length and then Sections'Length <= SR'Length
       and then Sections'Length <= Offsets'Length and then M in Sections'Range
       and then Descriptors_Upto (Sections, Devs, Pool, Word8, Word16, SR, Offsets, F, M, B)
       and then Word_Bytes (B, Desc_At (F, M) + Descriptor_Id, U32'Mod (Sections (M).Id))
       and then Word_Bytes (B, Desc_At (F, M) + Descriptor_Name_Offset, Offsets (M))
       and then Optional_Word (Devs, Pool, Word8 (M), B, Desc_At (F, M) + Descriptor_Word8_At)
       and then Word_Bytes (B, Desc_At (F, M) + Descriptor_Sec_Rel, SR (M))
       and then Optional_Word (Devs, Pool, Word16 (M), B, Desc_At (F, M) + Descriptor_Word16_At),
     Post => Descriptors_Upto (Sections, Devs, Pool, Word8, Word16, SR, Offsets, F, M + 1, B);

   function Name_End (Sections : Section_Array; Offsets : U32_Array; F : Frame; R : Big) return Big is
     (Name_At (Sections, Offsets, F, R) + 1 + Name_Len (Sections, R))
   with Pre => Sections'First = 0 and then Offsets'First = 0 and then R in Offsets'Range and then R in Sections'Range;

   function Name_Image (Sections : Section_Array; Pool : Byte_Array; Offsets : U32_Array; F : Frame; R : Big; B : Byte_Array)
     return Boolean
   is
     (Sections'First = 0 and then Pool'First = 0 and then Offsets'First = 0 and then B'First = 0
       and then Fits (B'Length, Name_At (Sections, Offsets, F, R), 1 + Name_Len (Sections, R))
      and then B (Name_At (Sections, Offsets, F, R)) = U8 (Name_Len (Sections, R) mod U8_Modulus)
      and then Fits (Pool'Length, Big (Sections (R).Name.First), Name_Len (Sections, R))
      and then Same (B, Name_At (Sections, Offsets, F, R) + 1, Pool, Big (Sections (R).Name.First),
                     Name_Len (Sections, R)))
   with Pre => R in Offsets'Range and then R in Sections'Range;

   function Names_Upto
     (Sections : Section_Array; Pool : Byte_Array; By_Name : U32_Array; Offsets : U32_Array; F : Frame; M : Big; P : Big;
      B        : Byte_Array) return Boolean
   is
     (Sections'First = 0 and then Pool'First = 0 and then By_Name'First = 0 and then Offsets'First = 0
       and then B'First = 0 and then M in 0 .. F.Named
      and then (for all K in 0 .. M - 1 =>
                  Name_End (Sections, Offsets, F, Big (By_Name (K))) <= P
                  and then Name_Image (Sections, Pool, Offsets, F, Big (By_Name (K)), B)))
   with
     Pre => Framed (F, Sections'Length) and then Name_Inverse (Sections, By_Name, F.Named)
       and then Sections'Length <= Offsets'Length;

   procedure Name_Below
     (Sections : Section_Array; Pool : Byte_Array; Offsets : U32_Array; F : Frame; R : Big; P : Big; B1 : Byte_Array; B2 : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Pool'First = 0 and then Offsets'First = 0 and then B2'First = 0
       and then R in Offsets'Range and then R in Sections'Range
       and then Name_Image (Sections, Pool, Offsets, F, R, B1) and then Name_End (Sections, Offsets, F, R) <= P
       and then Below (B1, B2, P),
     Post => Name_Image (Sections, Pool, Offsets, F, R, B2);

   procedure Names_Below
     (Sections : Section_Array;
      Pool     : Byte_Array;
      By_Name  : U32_Array;
      Offsets  : U32_Array;
      F        : Frame;
      M        : Big;
      P        : Big;
      B1       : Byte_Array;
      B2       : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Pool'First = 0 and then By_Name'First = 0 and then Offsets'First = 0
       and then B2'First = 0 and then Framed (F, Sections'Length) and then Name_Inverse (Sections, By_Name, F.Named)
       and then Sections'Length <= Offsets'Length
       and then Names_Upto (Sections, Pool, By_Name, Offsets, F, M, P, B1) and then Below (B1, B2, P),
     Post => Names_Upto (Sections, Pool, By_Name, Offsets, F, M, P, B2);

   procedure Entries_Whole (Sections : Section_Array; Firsts : U32_Array; F : Frame; B : Byte_Array) with
     Pre  => Sections'First = 0 and then Firsts'First = 0 and then B'First = 0 and then Framed (F, Sections'Length)
       and then Blocks_Of (Sections, Firsts, F.Blocks)
       and then Entries_Upto (Sections, Firsts, F, F.Blocks, B),
     Post => Entries_Image (Sections, Firsts, F, B);

   procedure Descriptors_Whole
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Word8    : U32_Array;
      Word16   : U32_Array;
      SR       : U32_Array;
      Offsets  : U32_Array;
      F        : Frame;
      B        : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Word8'First = 0
       and then Word16'First = 0 and then SR'First = 0 and then Offsets'First = 0 and then B'First = 0
       and then Framed (F, Sections'Length) and then Sections'Length <= Word8'Length
       and then Sections'Length <= Word16'Length and then Sections'Length <= SR'Length
       and then Sections'Length <= Offsets'Length
       and then Descriptors_Upto (Sections, Devs, Pool, Word8, Word16, SR, Offsets, F, Sections'Length, B),
     Post => Descriptors_Image (Sections, Devs, Pool, Word8, Word16, SR, Offsets, F, B);

   procedure Names_Whole
     (Sections : Section_Array; Pool : Byte_Array; By_Name : U32_Array; Offsets : U32_Array; F : Frame; P : Big; B : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Pool'First = 0 and then By_Name'First = 0 and then Offsets'First = 0
       and then B'First = 0 and then Framed (F, Sections'Length) and then Name_Inverse (Sections, By_Name, F.Named)
       and then Sections'Length <= Offsets'Length
       and then Names_Upto (Sections, Pool, By_Name, Offsets, F, F.Named, P, B),
     Post => Names_Image (Sections, Pool, By_Name, Offsets, F, B);

   function Info_Parts
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Files    : File_Devs;
      Word8    : U32_Array;
      Word16   : U32_Array;
      SR       : U32_Array;
      By_Name  : U32_Array;
      Firsts   : U32_Array;
      Offsets  : U32_Array;
      F        : Frame;
      B        : Byte_Array) return Boolean
   with
     Pre  => Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Word8'First = 0
       and then Word16'First = 0 and then SR'First = 0 and then By_Name'First = 0 and then Firsts'First = 0
       and then Offsets'First = 0 and then B'First = 0 and then Framed (F, Sections'Length)
       and then Sections'Length <= Word8'Length
       and then Sections'Length <= Word16'Length and then Sections'Length <= SR'Length
       and then Sections'Length <= Offsets'Length and then Name_Inverse (Sections, By_Name, F.Named)
       and then Blocks_Of (Sections, Firsts, F.Blocks),
     Post => Info_Parts'Result
             = (Info_Head_Image (Devs, Pool, Files, F, Sections'Length, B)
                and then Entries_Image (Sections, Firsts, F, B)
                and then Descriptors_Image (Sections, Devs, Pool, Word8, Word16, SR, Offsets, F, B)
                and then Names_Image (Sections, Pool, By_Name, Offsets, F, B)
                and then Trailer_Image (Devs, Pool, Files, F, Sections'Length, B));

   procedure Info_Pack
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Files    : File_Devs;
      Word8    : U32_Array;
      Word16   : U32_Array;
      SR       : U32_Array;
      By_Name  : U32_Array;
      Firsts   : U32_Array;
      Offsets  : U32_Array;
      F        : Frame;
      P        : Big;
      B        : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Word8'First = 0
       and then Word16'First = 0 and then SR'First = 0 and then By_Name'First = 0 and then Firsts'First = 0
       and then Offsets'First = 0 and then B'First = 0 and then Framed (F, Sections'Length)
       and then Sections'Length <= Word8'Length
       and then Sections'Length <= Word16'Length and then Sections'Length <= SR'Length
       and then Sections'Length <= Offsets'Length and then Name_Inverse (Sections, By_Name, F.Named)
       and then Blocks_Of (Sections, Firsts, F.Blocks)
       and then Info_Head_Image (Devs, Pool, Files, F, Sections'Length, B)
       and then Entries_Upto (Sections, Firsts, F, F.Blocks, B)
       and then Descriptors_Upto (Sections, Devs, Pool, Word8, Word16, SR, Offsets, F, Sections'Length, B)
       and then Names_Upto (Sections, Pool, By_Name, Offsets, F, F.Named, P, B)
       and then Trailer_Image (Devs, Pool, Files, F, Sections'Length, B),
     Post => Info_Parts (Sections, Devs, Pool, Files, Word8, Word16, SR, By_Name, Firsts, Offsets, F, B);

   procedure Encodes_Pack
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
      Offsets  : U32_Array;
      F        : Frame;
      B        : Byte_Array)
   with
     Pre  => Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Gap'First = 0
       and then Word8'First = 0 and then Word16'First = 0 and then Order'First = 0 and then By_Name'First = 0
       and then Firsts'First = 0 and then SR'First = 0 and then Lens'First = 0 and then Offsets'First = 0
       and then B'First = 0
       and then Laid_Out (Sections, Devs, Pool, Files, Gap, Word8, Word16, Order, By_Name, Firsts, SR, Lens, Offsets, F)
       and then Sections'Length <= Word8'Length and then Sections'Length <= Word16'Length
       and then B'Length = Total (F, Sections'Length)
       and then Header_Image (File, Devs, Pool, Files, F, Sections'Length, B)
       and then Data_Image (Sections, Devs, Pool, Order, Gap, SR, Lens, B)
       and then Info_Parts (Sections, Devs, Pool, Files, Word8, Word16, SR, By_Name, Firsts, Offsets, F, B),
     Post => Container_Encodes
               (File, Sections, Devs, Pool, Files, Gap, Word8, Word16, Order, By_Name, Firsts, SR, Lens, Offsets, F, B);

end Lw.Container_Frames;

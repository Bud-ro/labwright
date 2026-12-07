with Lw.Rows;      use Lw.Rows;
with Lw.Rules;     use Lw.Rules;
with Lw.Octets;    use Lw.Octets;
with Lw.Container; use Lw.Container;

package Lw.Container_Spec with
  Pure,
  Always_Terminates
is

   type File_Devs is array (File_Rule) of U32 with
     Convention => C;

   Max_Name : constant := 255;

   type Frame is record
      Lead      : Length;
      Info      : Length;
      Blocks    : Length;
      Named     : Length;
      Names_Len : Length;
      Trailing  : Length;
   end record with
     Convention => C;

   function Desc_Rel (F : Frame) return Big is (Entries + Entry_Size * F.Blocks);

   function Names_Rel (F : Frame; N : Big) return Big is (Desc_Rel (F) + Descriptor_Size * N) with
     Pre => N in 0 .. U32_Last;

   function Info_Size (F : Frame; N : Big) return Big is (Names_Rel (F, N) + F.Names_Len) with
     Pre => N in 0 .. U32_Last;

   function Total (F : Frame; N : Big) return Big is (F.Info + Info_Size (F, N) + F.Trailing) with
     Pre => N in 0 .. U32_Last;

   function Framed (F : Frame; N : Big) return Boolean is
     (N in 0 .. U32_Last and then F.Blocks <= N and then F.Named <= N and then F.Info >= Data_Offset + F.Lead
      and then Info_Size (F, N) <= U32_Last and then Total (F, N) <= U32_Last);

   function Word_Bytes (B : Byte_Array; At_Offset : Big; Value : U32) return Boolean is
     (B'First = 0 and then Fits (B'Length, At_Offset, Word)
      and then B (At_Offset) = Byte_Of (Value, 3 * Byte_Bits)
      and then B (At_Offset + 1) = Byte_Of (Value, 2 * Byte_Bits)
      and then B (At_Offset + 2) = Byte_Of (Value, Byte_Bits)
      and then B (At_Offset + 3) = Byte_Of (Value, 0));

   function Half_Bytes (B : Byte_Array; At_Offset : Big; Value : U16) return Boolean is
     (B'First = 0 and then Fits (B'Length, At_Offset, Be16_Size)
      and then B (At_Offset) = High_Byte (Value)
      and then B (At_Offset + 1) = Low_Byte (Value));

   function Matches (Devs : Deviation_Array; D : Big; R : Deviation_Rule; Row : Big) return Boolean is
     (Devs'First = 0 and then Devs (D).Rule = Code (R) and then (R in File_Rule or else Big (Devs (D).Row) = Row))
   with Pre => D in Devs'Range;

   function Last_Match_Upto
     (Devs : Deviation_Array; R : Deviation_Rule; Row : Big; V : U32; Upto : Big) return Boolean
   is
     (Devs'First = 0 and then (if V = None then (for all D in 0 .. Upto - 1 => not Matches (Devs, D, R, Row))
      else Big (V) < Upto and then Matches (Devs, Big (V), R, Row)
        and then (for all D in Big (V) + 1 .. Upto - 1 => not Matches (Devs, D, R, Row))))
   with Pre => Upto in 0 .. Devs'Length;

   function Last_Match (Devs : Deviation_Array; R : Deviation_Rule; Row : Big; V : U32) return Boolean is
     (Devs'First = 0 and then Last_Match_Upto (Devs, R, Row, V, Devs'Length));

   function Dev_Len (Devs : Deviation_Array; V : U32) return Big is
     (if Big (V) < Devs'Length then Big (Devs (Big (V)).Content.Len) else 0)
   with Pre => Devs'First = 0, Post => Dev_Len'Result in 0 .. U32_Last;

   function Dev_Fits (Devs : Deviation_Array; Pool : Byte_Array; V : U32) return Boolean is
     (Devs'First = 0 and then Pool'First = 0 and then (V = None
      or else (Big (V) < Devs'Length
               and then Fits (Pool'Length, Big (Devs (Big (V)).Content.First), Big (Devs (Big (V)).Content.Len)))));

   function Dev_Sized (Devs : Deviation_Array; R : Deviation_Rule; V : U32) return Boolean is
     (Devs'First = 0 and then (V = None or else not Fixed_Len (R) or else Dev_Len (Devs, V) = Big (Deviation_Len (R))));

   function Dev_Bytes (Devs : Deviation_Array; Pool : Byte_Array; V : U32; B : Byte_Array; At_Offset : Big) return Boolean is
     (Devs'First = 0 and then Pool'First = 0 and then B'First = 0 and then Big (V) < Devs'Length
      and then Fits (Pool'Length, Big (Devs (Big (V)).Content.First), Big (Devs (Big (V)).Content.Len))
      and then Fits (B'Length, At_Offset, Big (Devs (Big (V)).Content.Len))
      and then Same (B, At_Offset, Pool, Big (Devs (Big (V)).Content.First), Big (Devs (Big (V)).Content.Len)));

   function Files_Indexed (Devs : Deviation_Array; Pool : Byte_Array; Files : File_Devs) return Boolean is
     (Devs'First = 0 and then Pool'First = 0 and then (for all R in File_Rule =>
        Last_Match (Devs, R, 0, Files (R)) and then Dev_Fits (Devs, Pool, Files (R))
        and then Dev_Sized (Devs, R, Files (R))));

   function Rows_Indexed (Devs : Deviation_Array; Pool : Byte_Array; R : Deviation_Rule; Idx : U32_Array; N : Big)
     return Boolean
   is
     (Devs'First = 0 and then Pool'First = 0 and then Idx'First = 0 and then N in 0 .. Idx'Length
      and then (for all S in 0 .. N - 1 =>
                  Last_Match (Devs, R, S, Idx (S)) and then Dev_Fits (Devs, Pool, Idx (S))
                  and then Dev_Sized (Devs, R, Idx (S))));

   function Data_Inverse (Sections : Section_Array; Order : U32_Array) return Boolean is
     (Sections'First = 0 and then Order'First = 0 and then Sections'Length <= Order'Length
      and then (for all R in Sections'Range =>
                  Big (Sections (R).Data_Order) < Sections'Length
                  and then Big (Order (Big (Sections (R).Data_Order))) = R)
      and then (for all K in 0 .. Big (Sections'Length) - 1 =>
                  Big (Order (K)) < Sections'Length and then Big (Sections (Big (Order (K))).Data_Order) = K));

   function Name_Inverse (Sections : Section_Array; By_Name : U32_Array; Named : Big) return Boolean is
     (Sections'First = 0 and then By_Name'First = 0 and then Named in 0 .. Sections'Length
       and then Sections'Length <= By_Name'Length
      and then (for all R in Sections'Range =>
                  Sections (R).Name_Order = None
                  or else (Big (Sections (R).Name_Order) < Named
                           and then Big (By_Name (Big (Sections (R).Name_Order))) = R))
      and then (for all K in 0 .. Named - 1 =>
                  Big (By_Name (K)) < Sections'Length and then Big (Sections (Big (By_Name (K))).Name_Order) = K));

   function Start_Of (Sec_Rels : U32_Array; R : Big) return Big is (Data_Offset + Big (Sec_Rels (R))) with
     Pre => Sec_Rels'First = 0 and then R in Sec_Rels'Range;

   function End_Of (Sec_Rels : U32_Array; Lens : U32_Array; R : Big) return Big is
     (Start_Of (Sec_Rels, R) + Word + Big (Lens (R)))
   with Pre => Sec_Rels'First = 0 and then Lens'First = 0 and then R in Sec_Rels'Range and then R in Lens'Range;

   function Gap_Of (Devs : Deviation_Array; Gap : U32_Array; Sec_Rels : U32_Array; Lens : U32_Array; R : Big) return Big is
     (if Gap (R) /= None then Dev_Len (Devs, Gap (R)) else Pad_Len (End_Of (Sec_Rels, Lens, R)))
   with Pre => Devs'First = 0 and then Gap'First = 0 and then Sec_Rels'First = 0 and then Lens'First = 0
     and then R in Sec_Rels'Range and then R in Lens'Range and then R in Gap'Range;

   function Data_Ready (Sections : Section_Array; Order : U32_Array; Gap : U32_Array; Sec_Rels : U32_Array; Lens : U32_Array)
     return Boolean
   is
     (Sections'First = 0 and then Order'First = 0 and then Gap'First = 0 and then Sec_Rels'First = 0
       and then Lens'First = 0 and then Data_Inverse (Sections, Order) and then Sections'Length <= Gap'Length
      and then Sections'Length <= Sec_Rels'Length and then Sections'Length <= Lens'Length);

   function Next_Of (Sections : Section_Array; Order : U32_Array; Sec_Rels : U32_Array; Info : Big; K : Big) return Big is
     (if K + 1 = Sections'Length then Info else Start_Of (Sec_Rels, Big (Order (K + 1))))
   with
     Pre => Order'First = 0 and then Sec_Rels'First = 0 and then Data_Inverse (Sections, Order)
       and then Sections'Length <= Sec_Rels'Length
       and then K in 0 .. Big (Sections'Length) - 1;

   function Data_Chain
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Order    : U32_Array;
      Gap      : U32_Array;
      Sec_Rels : U32_Array;
      Lens     : U32_Array;
      Lead     : Big;
      Info     : Big) return Boolean
   is
     (Sections'First = 0 and then Devs'First = 0 and then Order'First = 0 and then Gap'First = 0
       and then Sec_Rels'First = 0 and then Lens'First = 0
       and then (if Sections'Length = 0 then Info = Data_Offset + Lead
       else Big (Sec_Rels (Big (Order (0)))) = Lead)
      and then (for all K in 0 .. Big (Sections'Length) - 1 =>
                  Next_Of (Sections, Order, Sec_Rels, Info, K)
                  = End_Of (Sec_Rels, Lens, Big (Order (K))) + Gap_Of (Devs, Gap, Sec_Rels, Lens, Big (Order (K)))))
   with Pre => Data_Ready (Sections, Order, Gap, Sec_Rels, Lens);

   function Blocks_Of (Sections : Section_Array; Firsts : U32_Array; Blocks : Big) return Boolean is
     (Sections'First = 0 and then Firsts'First = 0 and then Blocks in 0 .. Sections'Length
       and then Blocks < Firsts'Length
      and then (Sections'Length = 0) = (Blocks = 0)
      and then Firsts (0) = 0 and then Big (Firsts (Blocks)) = Sections'Length
      and then (for all Bk in 0 .. Blocks => Big (Firsts (Bk)) <= Sections'Length)
      and then (for all Bk in 0 .. Blocks - 1 => Firsts (Bk) < Firsts (Bk + 1))
      and then (for all Bk in 0 .. Blocks - 1 =>
                  (for all R in Big (Firsts (Bk)) + 1 .. Big (Firsts (Bk + 1)) - 1 =>
                     Sections (R).Tag = Sections (R - 1).Tag))
      and then (for all Bk in 1 .. Blocks - 1 =>
                  Sections (Big (Firsts (Bk))).Tag /= Sections (Big (Firsts (Bk)) - 1).Tag));

   function Name_Len (Sections : Section_Array; R : Big) return Big is (Big (Sections (R).Name.Len)) with
     Pre => Sections'First = 0 and then R in Sections'Range;

   function Next_Name
     (Sections : Section_Array; By_Name : U32_Array; Offsets : U32_Array; Named : Big; Names_Len : Big; K : Big) return Big
   is
     (if K + 1 = Named then Names_Len else Big (Offsets (Big (By_Name (K + 1)))))
   with
     Pre => By_Name'First = 0 and then Offsets'First = 0 and then Name_Inverse (Sections, By_Name, Named)
       and then Sections'Length <= Offsets'Length
       and then K in 0 .. Named - 1;

   function Names_Chain
     (Sections : Section_Array; By_Name : U32_Array; Offsets : U32_Array; Named : Big; Names_Len : Big) return Boolean
   is
     (Sections'First = 0 and then By_Name'First = 0 and then Offsets'First = 0
       and then (for all R in Sections'Range => (if Sections (R).Name_Order = None then Offsets (R) = Unnamed))
      and then (if Named = 0 then Names_Len = 0 else Offsets (Big (By_Name (0))) = 0)
      and then (for all K in 0 .. Named - 1 =>
                  Name_Len (Sections, Big (By_Name (K))) <= Max_Name
                  and then Next_Name (Sections, By_Name, Offsets, Named, Names_Len, K)
                           = Big (Offsets (Big (By_Name (K)))) + 1 + Name_Len (Sections, Big (By_Name (K)))))
   with Pre => Name_Inverse (Sections, By_Name, Named) and then Sections'Length <= Offsets'Length;

   function Laid_Out
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Files    : File_Devs;
      Gap      : U32_Array;
      Word8    : U32_Array;
      Word16   : U32_Array;
      Order    : U32_Array;
      By_Name  : U32_Array;
      Firsts   : U32_Array;
      Sec_Rels : U32_Array;
      Lens     : U32_Array;
      Offsets  : U32_Array;
      F        : Frame) return Boolean
   is
     (Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Gap'First = 0
       and then Word8'First = 0 and then Word16'First = 0 and then Order'First = 0 and then By_Name'First = 0
       and then Firsts'First = 0 and then Sec_Rels'First = 0 and then Lens'First = 0 and then Offsets'First = 0
       and then Framed (F, Sections'Length)
      and then Files_Indexed (Devs, Pool, Files)
      and then Rows_Indexed (Devs, Pool, Section_Gap, Gap, Sections'Length)
      and then Rows_Indexed (Devs, Pool, Descriptor_Word8, Word8, Sections'Length)
      and then Rows_Indexed (Devs, Pool, Descriptor_Word16, Word16, Sections'Length)
      and then F.Lead = (if Files (Data_Lead) = None then 0 else Dev_Len (Devs, Files (Data_Lead)))
      and then F.Trailing = (if Files (Trailing_Bytes) = None then 0 else Dev_Len (Devs, Files (Trailing_Bytes)))
      and then Data_Ready (Sections, Order, Gap, Sec_Rels, Lens)
      and then Data_Chain (Sections, Devs, Order, Gap, Sec_Rels, Lens, F.Lead, F.Info)
      and then Name_Inverse (Sections, By_Name, F.Named)
      and then Sections'Length <= Offsets'Length
      and then Names_Chain (Sections, By_Name, Offsets, F.Named, F.Names_Len)
      and then Blocks_Of (Sections, Firsts, F.Blocks));

   function Header_Image
     (File : Rows.File_Row; Devs : Deviation_Array; Pool : Byte_Array; Files : File_Devs; F : Frame; N : Big;
      B    : Byte_Array) return Boolean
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
                else Word_Bytes (B, Data_Size_At, U32 (F.Info - Data_Offset)))
      and then (if Files (Data_Lead) /= None then Dev_Bytes (Devs, Pool, Files (Data_Lead), B, Data_Offset)))
   with Pre => Framed (F, N);

   function Gap_Image
     (Devs : Deviation_Array; Pool : Byte_Array; Gap : U32_Array; Sec_Rels : U32_Array; Lens : U32_Array; R : Big; B : Byte_Array)
     return Boolean
   is
     (Devs'First = 0 and then Pool'First = 0 and then Gap'First = 0 and then Sec_Rels'First = 0
       and then Lens'First = 0 and then B'First = 0
       and then (if Gap (R) /= None then Dev_Bytes (Devs, Pool, Gap (R), B, End_Of (Sec_Rels, Lens, R))
      else Fits (B'Length, End_Of (Sec_Rels, Lens, R), Pad_Len (End_Of (Sec_Rels, Lens, R)))
        and then All_Zero (B, End_Of (Sec_Rels, Lens, R), Pad_Len (End_Of (Sec_Rels, Lens, R)))))
   with Pre => R in Sec_Rels'Range and then R in Lens'Range and then R in Gap'Range;

   function Section_Image
     (Devs : Deviation_Array; Pool : Byte_Array; Gap : U32_Array; Sec_Rels : U32_Array; Lens : U32_Array; R : Big; B : Byte_Array)
     return Boolean
   is
     (Devs'First = 0 and then Pool'First = 0 and then Gap'First = 0 and then Sec_Rels'First = 0
       and then Lens'First = 0 and then B'First = 0 and then Word_Bytes (B, Start_Of (Sec_Rels, R), Lens (R))
       and then Gap_Image (Devs, Pool, Gap, Sec_Rels, Lens, R, B))
   with Pre => R in Sec_Rels'Range and then R in Lens'Range and then R in Gap'Range;

   function Data_Image
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Order    : U32_Array;
      Gap      : U32_Array;
      Sec_Rels : U32_Array;
      Lens     : U32_Array;
      B        : Byte_Array) return Boolean
   is
     (Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Order'First = 0
       and then Gap'First = 0 and then Sec_Rels'First = 0 and then Lens'First = 0 and then B'First = 0
       and then (for all K in 0 .. Big (Sections'Length) - 1 =>
        Section_Image (Devs, Pool, Gap, Sec_Rels, Lens, Big (Order (K)), B)))
   with Pre => Data_Ready (Sections, Order, Gap, Sec_Rels, Lens);

   function Info_Head_Image
     (Devs : Deviation_Array; Pool : Byte_Array; Files : File_Devs; F : Frame; N : Big; B : Byte_Array) return Boolean
   is
     (Devs'First = 0 and then Pool'First = 0 and then B'First = 0
       and then (if Files (Header_Copy) /= None then Dev_Bytes (Devs, Pool, Files (Header_Copy), B, F.Info)
       else Fits (B'Length, F.Info, Container.Header_Len) and then Same (B, F.Info, B, 0, Container.Header_Len))
      and then (if Files (Reserved_Words) /= None
                then Dev_Bytes (Devs, Pool, Files (Reserved_Words), B, F.Info + Reserved_At)
                else Word_Bytes (B, F.Info + Reserved_At, 0)
                  and then Word_Bytes (B, F.Info + Reserved_At + Word, 0)
                  and then Word_Bytes (B, F.Info + Reserved_At + 2 * Word, Reserved_Last_Value))
      and then Word_Bytes (B, F.Info + Block_List_Rel_At, Block_List)
      and then Word_Bytes (B, F.Info + Name_Table_Rel_At, U32 (Names_Rel (F, N)))
      and then Word_Bytes (B, F.Info + Block_List, U32 ((F.Blocks - 1) mod 2 ** 32)))
   with Pre => Framed (F, N);

   function Entry_At (F : Frame; Bk : Big) return Big is (F.Info + Entries + Entry_Size * Bk) with
     Pre => Bk in 0 .. U32_Last;

   function Entries_Image (Sections : Section_Array; Firsts : U32_Array; F : Frame; B : Byte_Array) return Boolean is
     (Sections'First = 0 and then Firsts'First = 0 and then B'First = 0 and then (for all Bk in 0 .. F.Blocks - 1 =>
        Word_Bytes (B, Entry_At (F, Bk) + Entry_Tag, Sections (Big (Firsts (Bk))).Tag)
        and then Word_Bytes (B, Entry_At (F, Bk) + Entry_Count_Minus1, Firsts (Bk + 1) - Firsts (Bk) - 1)
        and then Word_Bytes
                   (B, Entry_At (F, Bk) + Entry_Desc_Rel,
                    U32 (Desc_Rel (F) + Descriptor_Size * Big (Firsts (Bk)) - Block_List))))
   with Pre => Framed (F, Sections'Length) and then Blocks_Of (Sections, Firsts, F.Blocks);

   function Desc_At (F : Frame; R : Big) return Big is (F.Info + Desc_Rel (F) + Descriptor_Size * R) with
     Pre => R in 0 .. U32_Last;

   function Optional_Word
     (Devs : Deviation_Array; Pool : Byte_Array; V : U32; B : Byte_Array; At_Offset : Big) return Boolean
   is
     (Devs'First = 0 and then Pool'First = 0 and then B'First = 0
       and then (if V /= None then Dev_Bytes (Devs, Pool, V, B, At_Offset) else Word_Bytes (B, At_Offset, 0)));

   function Descriptors_Image
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Word8    : U32_Array;
      Word16   : U32_Array;
      Sec_Rels : U32_Array;
      Offsets  : U32_Array;
      F        : Frame;
      B        : Byte_Array) return Boolean
   is
     (Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Word8'First = 0
       and then Word16'First = 0 and then Sec_Rels'First = 0 and then Offsets'First = 0 and then B'First = 0
       and then (for all R in Sections'Range =>
        Word_Bytes (B, Desc_At (F, R) + Descriptor_Id, U32'Mod (Sections (R).Id))
        and then Word_Bytes (B, Desc_At (F, R) + Descriptor_Name_Offset, Offsets (R))
        and then Optional_Word (Devs, Pool, Word8 (R), B, Desc_At (F, R) + Descriptor_Word8_At)
        and then Word_Bytes (B, Desc_At (F, R) + Descriptor_Sec_Rel, Sec_Rels (R))
        and then Optional_Word (Devs, Pool, Word16 (R), B, Desc_At (F, R) + Descriptor_Word16_At)))
   with
     Pre => Framed (F, Sections'Length) and then Sections'Length <= Word8'Length
       and then Sections'Length <= Word16'Length and then Sections'Length <= Sec_Rels'Length
       and then Sections'Length <= Offsets'Length;

   function Name_At (Sections : Section_Array; Offsets : U32_Array; F : Frame; R : Big) return Big is
     (F.Info + Names_Rel (F, Sections'Length) + Big (Offsets (R)))
   with Pre => Offsets'First = 0 and then R in Offsets'Range;

   function Names_Image
     (Sections : Section_Array; Pool : Byte_Array; By_Name : U32_Array; Offsets : U32_Array; F : Frame; B : Byte_Array)
     return Boolean
   is
     (Sections'First = 0 and then Pool'First = 0 and then By_Name'First = 0 and then Offsets'First = 0
       and then B'First = 0 and then (for all K in 0 .. F.Named - 1 =>
        Fits (B'Length, Name_At (Sections, Offsets, F, Big (By_Name (K))), 1 + Name_Len (Sections, Big (By_Name (K))))
        and then B (Name_At (Sections, Offsets, F, Big (By_Name (K))))
                 = U8 (Name_Len (Sections, Big (By_Name (K))) mod U8_Modulus)
        and then Fits (Pool'Length, Big (Sections (Big (By_Name (K))).Name.First),
                       Name_Len (Sections, Big (By_Name (K))))
        and then Same (B, Name_At (Sections, Offsets, F, Big (By_Name (K))) + 1, Pool,
                       Big (Sections (Big (By_Name (K))).Name.First), Name_Len (Sections, Big (By_Name (K))))))
   with
     Pre => Framed (F, Sections'Length) and then Name_Inverse (Sections, By_Name, F.Named)
       and then Sections'Length <= Offsets'Length;

   function Trailer_Image
     (Devs : Deviation_Array; Pool : Byte_Array; Files : File_Devs; F : Frame; N : Big; B : Byte_Array) return Boolean
   is
     (Devs'First = 0 and then Pool'First = 0 and then B'First = 0 and then (if Files (Trailing_Bytes) /= None
      then Dev_Bytes (Devs, Pool, Files (Trailing_Bytes), B, F.Info + Info_Size (F, N))))
   with Pre => Framed (F, N);

   function Container_Encodes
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
      Sec_Rels : U32_Array;
      Lens     : U32_Array;
      Offsets  : U32_Array;
      F        : Frame;
      B        : Byte_Array) return Boolean
   is
     (Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Gap'First = 0
       and then Word8'First = 0 and then Word16'First = 0 and then Order'First = 0 and then By_Name'First = 0
       and then Firsts'First = 0 and then Sec_Rels'First = 0 and then Lens'First = 0 and then Offsets'First = 0
       and then B'First = 0
       and then Laid_Out (Sections, Devs, Pool, Files, Gap, Word8, Word16, Order, By_Name, Firsts, Sec_Rels, Lens, Offsets, F)
      and then B'Length = Total (F, Sections'Length)
      and then Header_Image (File, Devs, Pool, Files, F, Sections'Length, B)
      and then Data_Image (Sections, Devs, Pool, Order, Gap, Sec_Rels, Lens, B)
      and then Info_Head_Image (Devs, Pool, Files, F, Sections'Length, B)
      and then Entries_Image (Sections, Firsts, F, B)
      and then Descriptors_Image (Sections, Devs, Pool, Word8, Word16, Sec_Rels, Offsets, F, B)
      and then Names_Image (Sections, Pool, By_Name, Offsets, F, B)
      and then Trailer_Image (Devs, Pool, Files, F, Sections'Length, B))
   with Ghost;

   function Bodies_At
     (Sections : Section_Array; Sec_Rels : U32_Array; Lens : U32_Array; Src : Byte_Array; Src_At : U32_Array; B : Byte_Array)
     return Boolean
   is
     (Sections'First = 0 and then Sec_Rels'First = 0 and then Lens'First = 0 and then Src'First = 0
       and then Src_At'First = 0 and then B'First = 0 and then Sections'Length <= Sec_Rels'Length
       and then Sections'Length <= Lens'Length
      and then Sections'Length <= Src_At'Length
      and then (for all R in Sections'Range =>
                  Fits (B'Length, Start_Of (Sec_Rels, R) + Word, Big (Lens (R)))
                  and then Fits (Src'Length, Big (Src_At (R)), Big (Lens (R)))
                  and then Same (B, Start_Of (Sec_Rels, R) + Word, Src, Big (Src_At (R)), Big (Lens (R)))))
   with Ghost;

end Lw.Container_Spec;

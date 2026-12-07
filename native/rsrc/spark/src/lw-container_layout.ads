with Lw.Rows;           use Lw.Rows;
with Lw.Rules;
with Lw.Container;
with Lw.Container_Spec; use Lw.Container_Spec;

package Lw.Container_Layout with
  Pure,
  Always_Terminates
is

   procedure Index_Devs
     (Devs   : Deviation_Array;
      Pool   : Byte_Array;
      N      : Big;
      Files  : out File_Devs;
      Gap    : in out U32_Array;
      Word8  : in out U32_Array;
      Word16 : in out U32_Array;
      Ok     : out Boolean)
   with
     Pre  => Devs'First = 0 and then Pool'First = 0 and then Gap'First = 0 and then Word8'First = 0
       and then Word16'First = 0 and then N in 0 .. Gap'Length and then N <= Word8'Length and then N <= Word16'Length,
     Post => (if Ok then
                Files_Indexed (Devs, Pool, Files)
                and then Rows_Indexed (Devs, Pool, Rules.Section_Gap, Gap, N)
                and then Rows_Indexed (Devs, Pool, Rules.Descriptor_Word8, Word8, N)
                and then Rows_Indexed (Devs, Pool, Rules.Descriptor_Word16, Word16, N));

   procedure Data_Order_Of (Sections : Section_Array; Order : in out U32_Array; Ok : out Boolean) with
     Pre  => Sections'First = 0 and then Order'First = 0 and then Sections'Length <= Order'Length,
     Post => (if Ok then Data_Inverse (Sections, Order));

   procedure Name_Order_Of (Sections : Section_Array; By_Name : in out U32_Array; Named : out Big; Ok : out Boolean) with
     Pre  => Sections'First = 0 and then By_Name'First = 0 and then Sections'Length <= By_Name'Length,
     Post => Named in 0 .. Sections'Length and then (if Ok then Name_Inverse (Sections, By_Name, Named));

   procedure Name_Offsets_Of
     (Sections  : Section_Array;
      By_Name   : U32_Array;
      Named     : Big;
      Offsets   : in out U32_Array;
      Names_Len : out Big;
      Ok        : out Boolean)
   with
     Pre  => Sections'First = 0 and then By_Name'First = 0 and then Offsets'First = 0
       and then Name_Inverse (Sections, By_Name, Named) and then Sections'Length <= Offsets'Length,
     Post => Names_Len in 0 .. U32_Last
       and then (if Ok then Names_Chain (Sections, By_Name, Offsets, Named, Names_Len));

   procedure Chain_Data
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Order    : U32_Array;
      Gap      : U32_Array;
      Lens     : U32_Array;
      Lead     : Big;
      Sec_Rels : in out U32_Array;
      Info     : out Big;
      Ok       : out Boolean)
   with
     Pre  => Sections'First = 0 and then Devs'First = 0 and then Order'First = 0 and then Gap'First = 0
       and then Lens'First = 0 and then Sec_Rels'First = 0 and then Data_Inverse (Sections, Order)
       and then Sections'Length <= Gap'Length
       and then Sections'Length <= Lens'Length and then Sections'Length <= Sec_Rels'Length
       and then Lead in 0 .. U32_Last,
     Post => (if Ok then
                Info in Container.Data_Offset + Lead .. U32_Last
                and then Data_Ready (Sections, Order, Gap, Sec_Rels, Lens)
                and then Data_Chain (Sections, Devs, Order, Gap, Sec_Rels, Lens, Lead, Info));

   procedure Chain_Blocks (Sections : Section_Array; Firsts : in out U32_Array; Blocks : out Big) with
     Pre  => Sections'First = 0 and then Firsts'First = 0 and then Sections'Length < Firsts'Length,
     Post => Blocks in 0 .. Sections'Length
       and then Blocks_Of (Sections, Firsts, Blocks);

   procedure Lay_Out
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Lens     : U32_Array;
      Files    : out File_Devs;
      Gap      : in out U32_Array;
      Word8    : in out U32_Array;
      Word16   : in out U32_Array;
      Order    : in out U32_Array;
      By_Name  : in out U32_Array;
      Firsts   : in out U32_Array;
      Sec_Rels : in out U32_Array;
      Offsets  : in out U32_Array;
      F        : out Frame;
      Large    : out Boolean;
      Ok       : out Boolean)
   with
     Pre  => Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Lens'First = 0
       and then Gap'First = 0 and then Word8'First = 0 and then Word16'First = 0 and then Order'First = 0
       and then By_Name'First = 0 and then Firsts'First = 0 and then Sec_Rels'First = 0 and then Offsets'First = 0
       and then Sections'Length <= Lens'Length and then Sections'Length <= Gap'Length
       and then Sections'Length <= Word8'Length and then Sections'Length <= Word16'Length
       and then Sections'Length <= Order'Length and then Sections'Length <= By_Name'Length
       and then Sections'Length < Firsts'Length and then Sections'Length <= Sec_Rels'Length
       and then Sections'Length <= Offsets'Length,
     Post => (if Ok then
                Laid_Out
                  (Sections, Devs, Pool, Files, Gap, Word8, Word16, Order, By_Name, Firsts, Sec_Rels, Lens, Offsets,
                   F));

   function Image_Holds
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
   with
     Pre  => Laid_Out
               (Sections, Devs, Pool, Files, Gap, Word8, Word16, Order, By_Name, Firsts, Sec_Rels, Lens, Offsets, F),
     Post => Image_Holds'Result
             = Container_Encodes
                 (File, Sections, Devs, Pool, Files, Gap, Word8, Word16, Order, By_Name, Firsts, Sec_Rels, Lens,
                  Offsets, F, B);

end Lw.Container_Layout;

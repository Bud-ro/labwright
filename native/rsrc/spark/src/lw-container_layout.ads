with Lw.Rows;           use Lw.Rows;
with Lw.Rules;
with Lw.Container;
with Lw.Container_Spec; use Lw.Container_Spec;

package Lw.Container_Layout with
  Pure,
  Always_Terminates
is

   procedure Index_Devs
     (Devs   : Deviation_Table;
      Pool   : Bytes;
      N      : Big;
      Files  : out File_Devs;
      Gap    : in out Words;
      Word8  : in out Words;
      Word16 : in out Words;
      Ok     : out Boolean)
   with
     Pre  => N in 0 .. Gap'Length and then N <= Word8'Length and then N <= Word16'Length,
     Post => (if Ok then
                Files_Indexed (Devs, Pool, Files)
                and then Rows_Indexed (Devs, Pool, Rules.Section_Gap, Gap, N)
                and then Rows_Indexed (Devs, Pool, Rules.Descriptor_Word8, Word8, N)
                and then Rows_Indexed (Devs, Pool, Rules.Descriptor_Word16, Word16, N));

   procedure Data_Order_Of (Sections : Section_Table; Order : in out Words; Ok : out Boolean) with
     Pre  => Sections'Length <= Order'Length,
     Post => (if Ok then Data_Inverse (Sections, Order));

   procedure Name_Order_Of (Sections : Section_Table; By_Name : in out Words; Named : out Big; Ok : out Boolean) with
     Pre  => Sections'Length <= By_Name'Length,
     Post => Named in 0 .. Sections'Length and then (if Ok then Name_Inverse (Sections, By_Name, Named));

   procedure Name_Offsets_Of
     (Sections  : Section_Table;
      By_Name   : Words;
      Named     : Big;
      Offsets   : in out Words;
      Names_Len : out Big;
      Ok        : out Boolean)
   with
     Pre  => Name_Inverse (Sections, By_Name, Named) and then Sections'Length <= Offsets'Length,
     Post => Names_Len in 0 .. U32_Last
       and then (if Ok then Names_Chain (Sections, By_Name, Offsets, Named, Names_Len));

   procedure Chain_Data
     (Sections : Section_Table;
      Devs     : Deviation_Table;
      Order    : Words;
      Gap      : Words;
      Lens     : Words;
      Lead     : Big;
      Sec_Rels : in out Words;
      Info     : out Big;
      Ok       : out Boolean)
   with
     Pre  => Data_Inverse (Sections, Order) and then Sections'Length <= Gap'Length
       and then Sections'Length <= Lens'Length and then Sections'Length <= Sec_Rels'Length
       and then Lead in 0 .. U32_Last,
     Post => (if Ok then
                Info in Container.Data_Offset + Lead .. U32_Last
                and then Data_Ready (Sections, Order, Gap, Sec_Rels, Lens)
                and then Data_Chain (Sections, Devs, Order, Gap, Sec_Rels, Lens, Lead, Info));

   procedure Chain_Blocks (Sections : Section_Table; Firsts : in out Words; Blocks : out Big) with
     Pre  => Sections'Length < Firsts'Length,
     Post => Blocks in 0 .. Sections'Length
       and then Blocks_Of (Sections, Firsts, Blocks);

   procedure Lay_Out
     (Sections : Section_Table;
      Devs     : Deviation_Table;
      Pool     : Bytes;
      Lens     : Words;
      Files    : out File_Devs;
      Gap      : in out Words;
      Word8    : in out Words;
      Word16   : in out Words;
      Order    : in out Words;
      By_Name  : in out Words;
      Firsts   : in out Words;
      Sec_Rels : in out Words;
      Offsets  : in out Words;
      F        : out Frame;
      Large    : out Boolean;
      Ok       : out Boolean)
   with
     Pre  => Sections'Length <= Lens'Length and then Sections'Length <= Gap'Length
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
      Sections : Section_Table;
      Devs     : Deviation_Table;
      Pool     : Bytes;
      Files    : File_Devs;
      Gap      : Words;
      Word8    : Words;
      Word16   : Words;
      Order    : Words;
      By_Name  : Words;
      Firsts   : Words;
      Sec_Rels : Words;
      Lens     : Words;
      Offsets  : Words;
      F        : Frame;
      B        : Bytes) return Boolean
   with
     Pre  => Laid_Out
               (Sections, Devs, Pool, Files, Gap, Word8, Word16, Order, By_Name, Firsts, Sec_Rels, Lens, Offsets, F),
     Post => Image_Holds'Result
             = Container_Encodes
                 (File, Sections, Devs, Pool, Files, Gap, Word8, Word16, Order, By_Name, Firsts, Sec_Rels, Lens,
                  Offsets, F, B);

end Lw.Container_Layout;

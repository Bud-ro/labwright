with Lw.Rows;             use Lw.Rows;
with Lw.Rules;            use Lw.Rules;
with Lw.Cursor;           use Lw.Cursor;
with Lw.Container;        use Lw.Container;
with Lw.Container_Spec;   use Lw.Container_Spec;
with Lw.Container_Frames; use Lw.Container_Frames;

package Lw.Container_Write with
  Pure,
  Always_Terminates
is

   procedure Put_Dev (B : in out Byte_Array; Pos : in out Big; Devs : Deviation_Array; Pool : Byte_Array; V : U32; Ok : in out Boolean)
   with
     Pre  => B'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Pos >= 0,
     Post => Wrote (B'Old, B, Ok'Old, Ok, Pos'Old, Pos, Dev_Len (Devs, V))
       and then (if Ok then Dev_Bytes (Devs, Pool, V, B, Pos'Old));

   procedure Put_Optional
     (B : in out Byte_Array; Pos : in out Big; Devs : Deviation_Array; Pool : Byte_Array; V : U32; Ok : in out Boolean)
   with
     Pre  => B'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Pos >= 0
       and then (V = None or else Dev_Len (Devs, V) = Word),
     Post => Wrote (B'Old, B, Ok'Old, Ok, Pos'Old, Pos, Word)
       and then (if Ok then Optional_Word (Devs, Pool, V, B, Pos'Old));

   procedure Write_Head
     (File  : Rows.File_Row;
      Devs  : Deviation_Array;
      Pool  : Byte_Array;
      Files : File_Devs;
      F     : Frame;
      N     : Big;
      B     : in out Byte_Array;
      Pos   : out Big;
      Ok    : out Boolean)
   with
     Pre  => Devs'First = 0 and then Pool'First = 0 and then B'First = 0 and then Framed (F, N)
       and then Files_Indexed (Devs, Pool, Files),
     Post => Pos >= 0
       and then (if Ok then Pos = Data_Offset and then Pos <= B'Length
                   and then Head_Image (File, Devs, Pool, Files, F, N, B));

   procedure Write_Header
     (File  : Rows.File_Row;
      Devs  : Deviation_Array;
      Pool  : Byte_Array;
      Files : File_Devs;
      F     : Frame;
      N     : Big;
      B     : in out Byte_Array;
      Pos   : out Big;
      Ok    : out Boolean)
   with
     Pre  => Devs'First = 0 and then Pool'First = 0 and then B'First = 0 and then Framed (F, N)
       and then Files_Indexed (Devs, Pool, Files) and then F.Lead = Lead_Of (Devs, Files),
     Post => Pos >= 0
       and then (if Ok then Pos = Data_Offset + F.Lead and then Pos <= B'Length
                   and then Header_Image (File, Devs, Pool, Files, F, N, B));

   procedure Write_Info_Head
     (Devs  : Deviation_Array;
      Pool  : Byte_Array;
      Files : File_Devs;
      F     : Frame;
      N     : Big;
      B     : in out Byte_Array;
      Pos   : in out Big;
      Ok    : in out Boolean)
   with
     Pre  => Devs'First = 0 and then Pool'First = 0 and then B'First = 0 and then Framed (F, N)
       and then Files_Indexed (Devs, Pool, Files) and then Pos = F.Info and then Pos <= B'Length,
     Post => Pos >= 0
       and then (if Ok then Pos = F.Info + Entries and then Pos <= B'Length and then Below (B'Old, B, F.Info)
                   and then Info_Head_Image (Devs, Pool, Files, F, N, B));

   procedure Write_Entries
     (Sections : Section_Array; Firsts : U32_Array; F : Frame; B : in out Byte_Array; Pos : in out Big; Ok : in out Boolean)
   with
     Pre  => Sections'First = 0 and then Firsts'First = 0 and then B'First = 0 and then Framed (F, Sections'Length)
       and then Blocks_Of (Sections, Firsts, F.Blocks)
       and then Pos = F.Info + Entries and then Pos <= B'Length,
     Post => Pos >= 0
       and then (if Ok then Pos = F.Info + Desc_Rel (F) and then Pos <= B'Length and then Below (B'Old, B, Pos'Old)
                   and then Entries_Upto (Sections, Firsts, F, F.Blocks, B));

   procedure Write_Descriptors
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Word8    : U32_Array;
      Word16   : U32_Array;
      SR       : U32_Array;
      Offsets  : U32_Array;
      F        : Frame;
      B        : in out Byte_Array;
      Pos      : in out Big;
      Ok       : in out Boolean)
   with
     Pre  => Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Word8'First = 0
       and then Word16'First = 0 and then SR'First = 0 and then Offsets'First = 0 and then B'First = 0
       and then Framed (F, Sections'Length) and then Sections'Length <= Word8'Length
       and then Sections'Length <= Word16'Length and then Sections'Length <= SR'Length
       and then Sections'Length <= Offsets'Length
       and then Rows_Indexed (Devs, Pool, Descriptor_Word8, Word8, Sections'Length)
       and then Rows_Indexed (Devs, Pool, Descriptor_Word16, Word16, Sections'Length)
       and then Pos = F.Info + Desc_Rel (F) and then Pos <= B'Length,
     Post => Pos >= 0
       and then (if Ok then Pos = F.Info + Names_Rel (F, Sections'Length) and then Pos <= B'Length
                   and then Below (B'Old, B, Pos'Old)
                   and then Descriptors_Upto (Sections, Devs, Pool, Word8, Word16, SR, Offsets, F, Sections'Length, B));

   procedure Write_Names
     (Sections : Section_Array;
      Pool     : Byte_Array;
      By_Name  : U32_Array;
      Offsets  : U32_Array;
      F        : Frame;
      B        : in out Byte_Array;
      Pos      : in out Big;
      Ok       : in out Boolean)
   with
     Pre  => Sections'First = 0 and then Pool'First = 0 and then By_Name'First = 0 and then Offsets'First = 0
       and then B'First = 0 and then Framed (F, Sections'Length) and then Name_Inverse (Sections, By_Name, F.Named)
       and then Sections'Length <= Offsets'Length
       and then Names_Chain (Sections, By_Name, Offsets, F.Named, F.Names_Len)
       and then Pos = F.Info + Names_Rel (F, Sections'Length) and then Pos <= B'Length,
     Post => Pos >= 0
       and then (if Ok then Pos = F.Info + Info_Size (F, Sections'Length) and then Pos <= B'Length
                   and then Below (B'Old, B, Pos'Old)
                   and then Names_Upto (Sections, Pool, By_Name, Offsets, F, F.Named, Pos, B));

   procedure Write_Info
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
      B        : in out Byte_Array;
      Pos      : in out Big;
      Ok       : in out Boolean)
   with
     Pre  => Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Word8'First = 0
       and then Word16'First = 0 and then SR'First = 0 and then By_Name'First = 0 and then Firsts'First = 0
       and then Offsets'First = 0 and then B'First = 0 and then Framed (F, Sections'Length)
       and then Files_Indexed (Devs, Pool, Files)
       and then F.Trailing = (if Files (Trailing_Bytes) = None then 0 else Dev_Len (Devs, Files (Trailing_Bytes)))
       and then Sections'Length <= Word8'Length and then Sections'Length <= Word16'Length
       and then Sections'Length <= SR'Length and then Sections'Length <= Offsets'Length
       and then Rows_Indexed (Devs, Pool, Descriptor_Word8, Word8, Sections'Length)
       and then Rows_Indexed (Devs, Pool, Descriptor_Word16, Word16, Sections'Length)
       and then Name_Inverse (Sections, By_Name, F.Named)
       and then Names_Chain (Sections, By_Name, Offsets, F.Named, F.Names_Len)
       and then Blocks_Of (Sections, Firsts, F.Blocks)
       and then Pos = F.Info and then Pos <= B'Length,
     Post => Pos >= 0
       and then (if Ok then Pos = Total (F, Sections'Length) and then Pos <= B'Length
                   and then Below (B'Old, B, F.Info)
                   and then Info_Parts (Sections, Devs, Pool, Files, Word8, Word16, SR, By_Name, Firsts, Offsets, F, B));

end Lw.Container_Write;

with Lw.Graph_Work; use Lw.Graph_Work;

package Lw.Geometry with
  Pure,
  Always_Terminates
is

   Half_Turn : constant := 2 ** 31;
   Full_Turn : constant := 2 ** 32;

   subtype Wide is Big range -Full_Turn .. Full_Turn - 1;

   function Wrap (V : Wide) return I32 is
     (if V >= Half_Turn then I32 (V - Full_Turn) elsif V < -Half_Turn then I32 (V + Full_Turn) else I32 (V));

   function Add (A : I32; B : I32) return I32 is (Wrap (Big (A) + Big (B)));

   function Sub (A : I32; B : I32) return I32 is (Wrap (Big (A) - Big (B)));

   function Neg (A : I32) return I32 is (Wrap (-Big (A)));

   function Signed (A : I32; Sign : I32) return I32 is (if Sign < 0 then Neg (A) elsif Sign = 0 then 0 else A);

   function Half (A : I32) return I32 is (A / 2);

   function Sign_Of (A : I32) return I32 is (if A < 0 then -1 elsif A = 0 then 0 else 1);

   type Point is record
      X : I32;
      Y : I32;
   end record with
     Convention => C;

   type Maybe_Point is record
      Known : Boolean;
      P     : Point;
   end record with
     Convention => C;

   function No_Point return Maybe_Point is ((Known => False, P => (0, 0)));

   function Known_Point (P : Point) return Maybe_Point is ((Known => True, P => P));

   type End_Faces is array (Big range 0 .. 1) of Boolean with
     Convention => C;

   function Width (R : Rect) return I32 is (Sub (R.Right, R.Left));

   function Height (R : Rect) return I32 is (Sub (R.Bottom, R.Top));

   function Positive_Box (R : Rect) return Boolean is (Width (R) > 0 and then Height (R) > 0);

   function Shift (R : Rect; Top : I32; Left : I32) return Rect is
     ((Left => Add (R.Left, Left), Top => Add (R.Top, Top), Right => Add (R.Right, Left),
       Bottom => Add (R.Bottom, Top)));

   subtype Area_Value is Big range -2 ** 62 .. 2 ** 62;

   function Area (R : Rect) return Area_Value is (Big (Width (R)) * Big (Height (R)));

   function Known_Rect (R : Rect) return Maybe_Rect is ((Known => True, Box => R));

end Lw.Geometry;

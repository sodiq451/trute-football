// Put your logo file in src/assets/ and name it logo.png
// (if it's .svg or .jpg, change the extension in the import below)
import logo from './assets/logo.png';

export default function Logo({ className = '', style }) {
  return <img src={logo} alt="Logo" className={className} style={style} />;
}